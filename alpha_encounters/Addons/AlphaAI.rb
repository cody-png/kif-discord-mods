#===============================================================================
# AlphaAI - instinctive battle intelligence for wild Alpha Pokemon
#
# This addon only adjusts move scores for opposing Alpha Pokemon in wild
# battles. It does not change ordinary wild Pokemon or trainer battles.
# It is independent of Smarter AI, but safely composes with its score hook.
#===============================================================================

module AlphaAI
  VERSION = "1.1.0"

  # Keep the behaviour instinctive rather than perfectly optimal.
  SCORE_VARIANCE = 0.06
  SETUP_STAGE_CAP = 2
  SETUP_FULL_HP = 0.75
  SETUP_MIN_MULT = 0.20
  SETUP_THREAT_PCT = 50.0
  SETUP_WEAK_ATTACK_PCT = 25.0
  SETUP_MIN_SCORE = 120
  SETUP_OVERBOOST_MULT = 0.55
  RECOVERY_COMFORTABLE_HP = 0.70
  RECOVERY_EMERGENCY_HP = 0.30
  DEBUFF_STAGE_CAP = -2

  # Offensive scoring stays deliberately modest: the engine already scores
  # damage, type matchups and move effects. AlphaAI adds tactical context rather
  # than replacing those calculations or scoring the same factors twice.
  SURE_KO_SAFETY = 0.90
  SURE_KO_BONUS = 20
  ESTIMATED_KO_BONUS = 7
  PRESSURE_BONUS = 4
  WEAK_ATTACK_RATIO = 0.15
  WEAK_ATTACK_PENALTY = 0.88
  PRIORITY_THREAT_BONUS = 5

  SETUP_STATS = {
    "01C" => [:ATTACK],
    "024" => [:ATTACK],
    "025" => [:ATTACK],
    "026" => [:ATTACK],
    "027" => [:ATTACK, :SPECIAL_ATTACK],
    "028" => [:ATTACK, :SPECIAL_ATTACK],
    "029" => [:ATTACK],
    "02B" => [:SPECIAL_ATTACK],
    "02C" => [:SPECIAL_ATTACK],
    "02E" => [:ATTACK],
    "032" => [:SPECIAL_ATTACK],
    "035" => [:ATTACK, :SPECIAL_ATTACK],
    "039" => [:SPECIAL_ATTACK]
  }.freeze

  DEBUFF_STATS = {
    "042" => [:ATTACK],
    "043" => [:DEFENSE],
    "044" => [:SPEED],
    "045" => [:SPECIAL_ATTACK],
    "046" => [:SPECIAL_DEFENSE],
    "047" => [:ACCURACY],
    "04A" => [:ATTACK, :DEFENSE],
    "04B" => [:ATTACK],
    "04C" => [:DEFENSE],
    "04D" => [:SPEED],
    "04E" => [:SPECIAL_ATTACK],
    "04F" => [:SPECIAL_DEFENSE]
  }.freeze

  RECOVERY_CODES = ["0D5", "0D6", "0D8", "16D"].freeze

  def self.log(message)
    return if !$DEBUG
    echo("[AlphaAI] #{message}\n")
  rescue StandardError
  end

  def self.wild_alpha?(ai, user)
    return false if !user || !user.respond_to?(:alpha?) || !user.alpha?
    battle = ai.instance_variable_get(:@battle)
    return false if !battle || !battle.wildBattle?
    return false if !battle.opposes?(user.index)
    return true
  rescue StandardError
    return false
  end

  def self.stage(battler, stat)
    return battler.stages[stat]
  rescue StandardError
    return 0
  end

  def self.foe_for(user)
    return user.pbDirectOpposing(true)
  rescue StandardError
    return nil
  end

  # Uses the engine's own rough-damage estimate where available.
  def self.best_damage(ai, attacker, defender)
    result = ai.bestMoveVsTarget(attacker, defender, 100)
    return 0 if !result || !result[0]
    return [result[0].to_f, (result[2] || 0).to_f].max
  rescue StandardError
    return 0
  end

  def self.relevant_setup?(user, stats)
    user.eachMove do |move|
      next if !move || !move.damagingMove? || move.baseDamage.to_i <= 0
      return true if stats.include?(:ATTACK) && move.physicalMove?(move.type)
      return true if stats.include?(:SPECIAL_ATTACK) && move.specialMove?(move.type)
    end
    return false
  rescue StandardError
    return true
  end

  def self.setup_score(ai, score, move, user, foe)
    stats = SETUP_STATS[move.function]
    return score if !stats || !foe || foe.fainted? || foe.hp <= 0

    # Avoid repeating boosts that are already at a useful stage.
    capped = stats.all? { |stat| stage(user, stat) >= SETUP_STAGE_CAP }
    if capped
      new_score = score * SETUP_OVERBOOST_MULT
      log("#{move.name}: over-boosting")
      return new_score
    end

    return score * 0.5 if !relevant_setup?(user, stats)

    # A setup move becomes less attractive as the Alpha gets worn down.
    hp_fraction = user.totalhp > 0 ? user.hp.to_f / user.totalhp : 1.0
    if hp_fraction < SETUP_FULL_HP
      multiplier = [hp_fraction / SETUP_FULL_HP, SETUP_MIN_MULT].max
      score *= multiplier
    end

    incoming = best_damage(ai, foe, user)
    incoming_pct = user.hp > 0 ? incoming * 100.0 / user.hp : 100.0
    if incoming_pct >= SETUP_THREAT_PCT
      score *= 0.35
      log("#{move.name}: incoming pressure")
    end

    # Don't spend a turn setting up when a useful attack is already available.
    outgoing = best_damage(ai, user, foe)
    outgoing_pct = foe.hp > 0 ? outgoing * 100.0 / foe.hp : 0
    if outgoing_pct < SETUP_WEAK_ATTACK_PCT && score >= SETUP_MIN_SCORE
      floor = 200 + outgoing_pct + 8
      score = [score, floor].max
    end
    return score
  rescue StandardError => e
    log("setup scoring skipped: #{e.class}")
    return score
  end

  def self.recovery_score(ai, score, move, user, foe)
    return score if !RECOVERY_CODES.include?(move.function)
    return score if user.totalhp <= 0
    hp_fraction = user.hp.to_f / user.totalhp
    return score * 0.35 if hp_fraction >= RECOVERY_COMFORTABLE_HP

    # If the opponent can likely knock the Alpha out before it can heal,
    # the recovery score should not pretend the heal will save it.
    return score if !foe || foe.fainted? || foe.hp <= 0
    incoming = best_damage(ai, foe, user)
    if incoming >= user.hp && hp_fraction > RECOVERY_EMERGENCY_HP
      log("#{move.name}: recovery unlikely to matter")
      return 0
    end
    return score
  rescue StandardError
    return score
  end

  def self.debuff_score(score, move, foe)
    stats = DEBUFF_STATS[move.function]
    return score if !stats || !foe
    return score * 0.35 if stats.all? { |stat| stage(foe, stat) <= DEBUFF_STAGE_CAP }
    return score
  rescue StandardError
    return score
  end

  # Offensive move judgement. pbRoughDamage is already used by the installed
  # Smarter AI and is part of the AI interface in this project. It provides the
  # engine's damage estimate, so type effectiveness and attacking/defending
  # stats are not reimplemented here.
  def self.offensive_score(ai, score, move, user, target)
    return score if !move || !move.damagingMove? || !target || target.fainted? || target.hp <= 0
    return score if !ai.respond_to?(:pbRoughDamage)

    damage = ai.pbRoughDamage(move, user, target, 100)
    return score if damage.nil? || damage <= 0
    damage = damage.to_f
    hp = target.hp.to_f
    ratio = damage / hp

    # A robust KO is worth preferring, but don't claim certainty against a
    # full-health Focus Sash / Sturdy target with a single-hit attack.
    blocked_ohko = target.hp == target.totalhp && !move.multiHitMove? &&
                   (target.hasActiveItem?(:FOCUSSASH) || target.hasActiveAbility?(:STURDY))
    if !blocked_ohko && damage * SURE_KO_SAFETY >= hp
      bonus = SURE_KO_BONUS + [[(ratio - 1.0) * 4.0, 8.0].min, 0.0].max
      log("#{move.name}: reliable knockout (+#{bonus.round(1)})")
      score += bonus
    elsif !blocked_ohko && ratio >= 1.0
      score += ESTIMATED_KO_BONUS
      log("#{move.name}: estimated knockout (+#{ESTIMATED_KO_BONUS})")
    elsif ratio >= 0.55
      score += PRESSURE_BONUS
    elsif ratio < WEAK_ATTACK_RATIO
      # Only discourage a very weak hit when another available attack is
      # substantially stronger. This avoids punishing weak-damage utility hits
      # when there is no better damaging option.
      strongest = best_damage(ai, user, target)
      if strongest >= damage * 2.5 && strongest >= hp * WEAK_ATTACK_RATIO
        score *= WEAK_ATTACK_PENALTY
        log("#{move.name}: low-impact attack")
      end
    end

    # Priority is valuable when it can interrupt a dangerous opposing attack.
    # Do not give a blanket bonus to every priority move.
    if move.priority.to_i > 0
      incoming = best_damage(ai, target, user)
      if incoming >= user.hp && user.hp > 0
        score += PRIORITY_THREAT_BONUS
        log("#{move.name}: priority against lethal pressure (+#{PRIORITY_THREAT_BONUS})")
      end
    end
    return score
  rescue StandardError => e
    log("offensive scoring skipped: #{e.class}: #{e.message}")
    return score
  end

  # Stable small variation for this move/target during the current decision.
  # Repeated score evaluations won't reroll and make the AI change its mind.
  def self.varied_score(ai, score, move, user, target)
    return score if score <= 0 || SCORE_VARIANCE <= 0
    battle = ai.instance_variable_get(:@battle)
    turn_key = [battle.object_id, battle.turnCount]
    cache = ai.instance_variable_get(:@alpha_ai_score_variance)
    if !cache || ai.instance_variable_get(:@alpha_ai_score_variance_turn) != turn_key
      cache = {}
      ai.instance_variable_set(:@alpha_ai_score_variance, cache)
      ai.instance_variable_set(:@alpha_ai_score_variance_turn, turn_key)
    end
    key = [user.index, target ? target.index : -1, move.id]
    cache[key] = (rand(2001) - 1000) / 1000.0 * SCORE_VARIANCE if !cache.key?(key)
    return score * (1.0 + cache[key])
  rescue StandardError
    return score
  end

  def self.adjust(ai, score, move, user, target)
    return score if score.nil? || score <= 0
    foe = foe_for(user)
    if move.damagingMove?
      score = offensive_score(ai, score, move, user, target || foe)
    elsif move.statusMove?
      score = setup_score(ai, score, move, user, foe)
      score = recovery_score(ai, score, move, user, foe)
      score = debuff_score(score, move, target) if target && target.index != user.index
    end
    return varied_score(ai, score, move, user, target || foe)
  rescue StandardError => e
    log("score adjustment failed: #{e.class}: #{e.message}")
    return score
  end
end

# Hook the existing scoring method instead of replacing the move chooser.
# This allows AlphaAI to work regardless of whether Smarter AI loaded before
# or after this addon.
if defined?(PokeBattle_AI) && PokeBattle_AI.method_defined?(:pbGetMoveScore)
  class PokeBattle_AI
    unless method_defined?(:alpha_ai_original_pbGetMoveScore)
      alias alpha_ai_original_pbGetMoveScore pbGetMoveScore

      def pbGetMoveScore(move, user, target, skill = 100)
        score = alpha_ai_original_pbGetMoveScore(move, user, target, skill)
        return score if !AlphaAI.wild_alpha?(self, user)
        return AlphaAI.adjust(self, score, move, user, target)
      rescue StandardError => e
        AlphaAI.log("falling back to original score: #{e.class}: #{e.message}")
        return score
      end
    end
  end
else
  AlphaAI.log("PokeBattle_AI#pbGetMoveScore not found; addon not installed")
end
