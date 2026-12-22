#===============================================================================
# Smarter AI - core: tuning numbers, tables, extension points, logging
#   Every number you may want to tune is here. 040_KIFER.rb adds to the tables
#   and overrides the extension points when KIF: Elite Redux is on.
#===============================================================================

module SmartAI
  INEFFECTIVE_PCT = 25.0   # best attack < this % of foe's current HP = ineffective
  VIABLE_MIN      = 140    # setup score DemICE must already give for rule 1
  DAMAGE_BASELINE = 200    # what DemICE gives any damaging move before damage%
  MARGIN          = 10     # how far above the weak attack the setup move lands
  STAGE_CAP       = 2      # rule 2 kicks in at this stage or higher
  OVERBOOST_MULT  = 0.6    # rule 2 score multiplier

  # Smart switching
  CRIPPLED_STAGE  = -2     # attacking stat this low (or lower) counts as crippled
  WORTH_SAVING    = 0.5    # fraction of max HP needed to be worth saving
  TOXIC_TICKS     = 4      # badly-poisoned counter that triggers a switch
  SWITCH_COOLDOWN = 3      # turns between smart switches on one side
  # Hard tactical emergencies (a sure incoming KO) remain deterministic.
  # Softer switch reasons are probabilistic so the AI does not always retreat.
  SWITCH_CRIPPLED_CHANCE = 70
  SWITCH_BURN_CHANCE     = 65
  SWITCH_TOXIC_CHANCE    = 60
  SWITCH_EXTRA_CHANCE    = 65

  # Small, cached score variation breaks near-ties without overturning strong
  # tactical choices. The same move keeps the same adjusted score for a whole
  # decision, even when the AI evaluates it more than once.
  SCORE_VARIANCE = 0.08  # +/- 8 percent

  # Sturdier KO check
  KO_SAFETY          = 0.9    # low damage roll: a KO must still land at 90% damage
  KO_BONUS_BASE      = 15     # sure-KO bonus
  KO_BONUS_MARGIN    = 10     # extra bonus at +100% overkill (capped)
  SHAKY_KO_PENALTY   = 20     # "lethal" by DemICE's estimate but not a sure KO
  KO_SKIP_FUNCTIONS  = ["070"]   # OHKO moves: DemICE has special handling

  # Recovery while outsped / take the KO
  RECOVERY_CODES        = ["0D5", "0D6", "0D8", "16D"]   # Recover, Roost, Synthesis, Shore Up
  KO_FIRST_STATUS_CAP   = 100                          # below any attacking move's score

  # Moves that only work on the user's first turn out (Fake Out; in Elite Redux
  # also Astonish, which 040_KIFER.rb maps back to this code)
  FIRST_TURN_ONLY = ["012"]

  # Setup moves that raise Def / Sp. Def / evasion: exempt from the two-hit KO rule
  DEFENSIVE_SETUP = ["01D", "01E", "02A", "02F", "033", "038", "024", "025",
                     "02B", "02C", "022", "034"]

  # Low-HP setup penalty
  SETUP_FULL_HP  = 0.75    # at or above this HP fraction, no penalty
  SETUP_MIN_MULT = 0.15    # floor of the multiplier

  # Unaware (function codes verified against the engine's move effect classes)
  UNAWARE_USELESS = ["01C", "01D", "01E", "022", "024", "025", "027", "028",
                     "029", "02A", "02C", "02E", "02F", "032", "033", "034",
                     "038", "039", "03A"]       # only raise stats Unaware ignores
  UNAWARE_MIXED   = ["026", "02B", "035", "036"]  # also raise Speed (not ignored)
  UNAWARE_OFFENSE_ONLY = ["01C", "027", "028", "029", "02E", "032", "039", "03A"]
  UNAWARE_MIXED_MULT   = 0.4

  # Debuff moves (status moves that lower the TARGET's stats)
  DEBUFF_VIABLE_MIN    = 100   # DemICE scores these low (~110 when useful, 0 when not)
  DEBUFF_FLOOR_PENALTY = 5     # a debuff lands this far below an equal setup move
  DEBUFF_STATS = {
    "042" => [:ATTACK],                          # Growl
    "043" => [:DEFENSE],                         # Tail Whip, Leer
    "044" => [:SPEED],                           # String Shot
    "045" => [:SPECIAL_ATTACK],                  # Confide
    "046" => [:SPECIAL_DEFENSE],
    "047" => [:ACCURACY],                        # Sand Attack, Smokescreen
    "04A" => [:ATTACK, :DEFENSE],                # Tickle
    "04B" => [:ATTACK],                          # Charm, Feather Dance
    "04C" => [:DEFENSE],                         # Screech
    "04D" => [:SPEED],                           # Scary Face, Cotton Spore
    "04E" => [:SPECIAL_ATTACK],                  # Captivate
    "04F" => [:SPECIAL_DEFENSE]                  # Fake Tears, Metal Sound
  }

  # Function code => stats it raises (taken from DemICE's EffectScores)
  SETUP_STATS = {
    "02E" => [:ATTACK],                          # Swords Dance
    "029" => [:ATTACK],                          # Hone Claws
    "024" => [:ATTACK],                          # Bulk Up
    "025" => [:ATTACK],                          # Coil
    "026" => [:ATTACK],                          # Dragon Dance
    "01C" => [:ATTACK],                          # Howl / Sharpen
    "02C" => [:SPECIAL_ATTACK],                  # Calm Mind
    "02B" => [:SPECIAL_ATTACK],                  # Quiver Dance
    "032" => [:SPECIAL_ATTACK],                  # Nasty Plot
    "039" => [:SPECIAL_ATTACK],                  # Tail Glow
    "027" => [:ATTACK, :SPECIAL_ATTACK],         # Work Up
    "028" => [:ATTACK, :SPECIAL_ATTACK],         # Growth
    "035" => [:ATTACK, :SPECIAL_ATTACK]          # Shell Smash
  }

  #=============================================================================
  # Extension points. The core returns the plain answer; 040_KIFER.rb overrides
  # these when KIF: Elite Redux is on, so the core never mentions another mod.
  #=============================================================================
  # A move's base function code. Elite Redux re-codes some attacks (Astonish
  # becomes a Fake Out clone); it overrides this to hand back the code they are
  # built on, so every table below keeps working.
  def self.function(move)
    return move.function
  end

  def self.first_turn_only?(move)
    return FIRST_TURN_ONLY.include?(function(move))
  end

  # A battler's stat stage (Elite Redux: a bleeding Pokemon's stages count as 0)
  def self.stage(battler, stat)
    return battler.stages[stat]
  end

  # True when raising stats is pointless for the user right now
  def self.setup_wasted?(battle, user)
    return false
  end

  # True when lowering this foe's stats is pointless right now
  def self.debuff_wasted?(foe)
    return false
  end

  # True when this battler can't switch even if the AI wanted to
  def self.cannot_switch?(battle, battler)
    return false
  end

  # Another reason to switch (a string), or nil
  def self.extra_switch_reason(ai, battle, me, best_me, worth, pct)
    return nil
  end

  #=============================================================================
  # Which AI is in charge. Newer KIF builds can use PIF's own AI instead of
  # DemICE's; every score in this mod is built for DemICE's scale, so nothing
  # here runs while PIF's AI is selected.
  #=============================================================================
  def self.demice_active?
    return true if !defined?(::KIF::PowerfulAI) || !::KIF::PowerfulAI.respond_to?(:on?)
    return ::KIF::PowerfulAI.on? ? true : false
  rescue StandardError
    return true
  end

  #=============================================================================
  # Logging
  #=============================================================================
  def self.sys_log(msg)
    ::KIF.log("[SmartAI] #{msg}") if defined?(::KIF) && ::KIF.respond_to?(:log)
  rescue StandardError
  end

  # Loads the KIF: Elite Redux support, once, if that mod is on. Called after
  # every script loads, and again from the AI hooks in case Elite Redux loaded
  # later (mod.json asks for load_after kif_er, but a manager may ignore it).
  def self.load_compat
    return if @compat_loaded
    return if !defined?(::KIFER::LOADED)
    @compat_loaded = true
    file = File.join(ROOT, "scripts", "040_KIFER.rb")
    begin
      load file
      sys_log("KIF: Elite Redux support loaded")
    rescue ScriptError, StandardError => e
      LOAD_ERRORS << "040_KIFER.rb: #{e.class}: #{e.message.lines.first.to_s.strip}"
      sys_log("040_KIFER.rb not loaded: #{e.class}: #{e.message.lines.first.to_s.strip}")
    end
  end

  def self.compat_loaded?
    return @compat_loaded ? true : false
  end

  def self.log(move, old_score, new_score, pct, why)
    return if !$DEBUG
    echo("\n[SmartAI] #{move.name}: #{old_score.round} -> #{new_score.round} " +
         "(best attack #{pct.round}% of foe HP; #{why})\n")
  end

  def self.report(err)
    return if $smartai_reported
    $smartai_reported = true
    echo("\n[SmartAI] error, using DemICE's score: #{err.class}: #{err.message}\n")
  end

  # Give each trainer a lightweight battle style. The style is fixed for that
  # trainer for the whole battle, so it creates personality rather than random
  # indecision. It is intentionally a small nudge, never a hard rule.
  def self.trainer_style(ai, battle, user)
    owner = battle.pbGetOwnerFromBattlerIndex(user.index) rescue nil
    return :balanced if !owner
    saved = owner.instance_variable_get(:@smartai_style_for_battle)
    return saved[1] if saved && saved[0] == battle.object_id
    style = [:aggressive, :tactical, :balanced, :opportunistic].sample
    owner.instance_variable_set(:@smartai_style_for_battle, [battle.object_id, style])
    sys_log("trainer style: #{style}") if $DEBUG
    return style
  rescue StandardError
    return :balanced
  end

  # A stable random modifier for one move/target pair during the current turn.
  # Cache it because DemICE asks for the same scores repeatedly while evaluating
  # setup, switching and the final move choice.
  def self.varied_score(ai, battle, score, move, user, target)
    return score if score <= 0 || battle.wildBattle? || SCORE_VARIANCE <= 0
    if move.damagingMove?
      est = ko_estimate(ai, move, user, target)
      return score if est && !est[1].nil? && est[1] >= 0   # protect sure KOs
    elsif first_ko_available?(ai, battle, user, target)
      return score                                      # preserve take-the-KO rule
    end

    style = trainer_style(ai, battle, user)
    modifier = 1.0
    case style
    when :aggressive
      modifier = move.damagingMove? ? 1.06 : 0.94
    when :tactical
      if move.statusMove? && (setup_move?(move, user, target) || debuff_move?(move, user, target))
        modifier = 1.06
      end
    end

    turn_key = [battle.object_id, battle.turnCount]
    cache = ai.instance_variable_get(:@smart_score_variance)
    cache = {} if !cache || ai.instance_variable_get(:@smart_score_variance_turn) != turn_key
    ai.instance_variable_set(:@smart_score_variance, cache)
    ai.instance_variable_set(:@smart_score_variance_turn, turn_key)
    key = [user.index, user.pokemonIndex, target.index, target.pokemonIndex, move.id]
    unless cache.key?(key)
      variance = (style == :opportunistic) ? SCORE_VARIANCE * 1.5 : SCORE_VARIANCE
      roll = rand(2001) - 1000
      cache[key] = (roll / 1000.0) * variance
    end
    return score * modifier * (1.0 + cache[key])
  end

  # Cache soft-switch rolls too: a repeated AI query in the same turn must not
  # change its mind just because the method was called again.
  def self.switch_chance?(battle, battler, reason, chance)
    return true if chance >= 100
    return false if chance <= 0
    turn = battle.turnCount
    cache = battle.instance_variable_get(:@smart_switch_rolls)
    cache = {} if !cache || battle.instance_variable_get(:@smart_switch_roll_turn) != turn
    battle.instance_variable_set(:@smart_switch_rolls, cache)
    battle.instance_variable_set(:@smart_switch_roll_turn, turn)
    key = [battler.index, battler.pokemonIndex, reason]
    cache[key] = (rand(100) < chance) unless cache.key?(key)
    return cache[key]
  end
end
