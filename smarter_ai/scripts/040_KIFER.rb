#===============================================================================
# Smarter AI - KIF: Elite Redux support
#   Loaded only when KIF: Elite Redux is on (SmartAI.load_compat checks
#   defined?(::KIFER::LOADED)), so none of this exists without it.
#
#   What Elite Redux changes that this mod has to respect:
#     - Innates: hasActiveAbility? already counts them, so Unaware, Sturdy,
#       Multiscale, Prankster, Triage... are seen with no change here.
#     - Bleeding: the Pokemon's stat stages count as 0. Raised or lowered stages
#       on a bleeder (or on a foe that bleeds) are worth nothing.
#     - Fog: every raised stat of a non-Ghost, non-Psychic Pokemon drops by 1 at
#       the end of each turn, so setup can't stick.
#     - Fear: an afraid Pokemon can't switch out.
#     - Frostbite: halves the Pokemon's special moves, like burn does physical.
#     - Changed moves: Astonish is a Fake Out clone (first turn only), via
#       KIFER.pif_function, so the first-turn-only guard applies to it too.
#     - Perish Body uses the same perish counter as Perish Song, so the perish
#       switch rule covers it.
#     - New moves with new function codes (Meditate, Sharpen, Mystic Dance,
#       Victory Dance, No Retreat, Clangorous Soul, Take Heart, Fillet Away,
#       Milk Drink / Soft-Boiled, Swallow, Smokescreen, Kinesis).
#   Elite Redux's own AI hooks already score fog, bleeding, frostbite, fear and
#   the new statuses; this file only keeps this mod's rules from fighting them.
#===============================================================================
module SmartAI
  #-----------------------------------------------------------------------------
  # Small safe wrappers over KIFER::AI (any failure means "no")
  #-----------------------------------------------------------------------------
  module KIFERCompat
    module_function

    def api?
      return defined?(::KIFER::AI) ? true : false
    end

    def bleeding?(b)
      return api? && ::KIFER::AI.bleeding?(b) ? true : false
    rescue StandardError
      return false
    end

    def frostbitten?(b)
      return api? && ::KIFER::AI.frostbitten?(b) ? true : false
    rescue StandardError
      return false
    end

    def fog?(battle)
      return api? && ::KIFER::AI.fog?(battle) ? true : false
    rescue StandardError
      return false
    end

    def stuck?(battler, battle)
      return api? && ::KIFER::AI.stuck?(battler, battle) ? true : false
    rescue StandardError
      return false
    end
  end

  #-----------------------------------------------------------------------------
  # New function codes (Elite Redux's own move classes)
  #-----------------------------------------------------------------------------
  SETUP_STATS.merge!(
    "KERC01" => [:ATTACK],                    # Meditate (Atk, Sp. Def)
    "KERC02" => [:ATTACK, :SPECIAL_ATTACK],   # Sharpen (higher attacking stat)
    "KERD12" => [:SPECIAL_ATTACK],            # Mystic Dance (Sp. Atk, Speed)
    "KERD13" => [:ATTACK],                    # Victory Dance (Atk, Def, Speed)
    "KERD49" => [:ATTACK, :SPECIAL_ATTACK],   # No Retreat (all five)
    "KERD78" => [:ATTACK, :SPECIAL_ATTACK],   # Clangorous Soul (all five)
    "KERD80" => [:SPECIAL_ATTACK],            # Take Heart (Sp. Atk, Sp. Def)
    "KERD93" => [:ATTACK, :SPECIAL_ATTACK]    # Fillet Away (Atk, Sp. Atk, Speed)
  )
  # They also raise Defense / Sp. Def: exempt from the two-hit KO rule
  DEFENSIVE_SETUP.concat(["KERC01", "KERD13", "KERD49", "KERD78", "KERD80"])
  # Unaware: only stats it ignores
  UNAWARE_USELESS.concat(["KERC01", "KERC02", "KERD80"])
  # Unaware: they also raise Speed, which it does not ignore
  UNAWARE_MIXED.concat(["KERD12", "KERD13", "KERD49", "KERD78", "KERD93"])
  UNAWARE_OFFENSE_ONLY.concat(["KERC02"])
  # Recovery: Milk Drink / Soft-Boiled, Swallow
  RECOVERY_CODES.concat(["KERC03", "KERC07"])
  # Lowers the target's accuracy
  DEBUFF_STATS.merge!(
    "KERA04" => [:ACCURACY],                  # Smokescreen
    "KERB05" => [:ACCURACY]                   # Kinesis
  )

  #-----------------------------------------------------------------------------
  # Overrides of the core's extension points
  #-----------------------------------------------------------------------------
  class << self
    # Elite Redux re-codes some attacks (Astonish = Fake Out clone, KERB02):
    # hand back the PIF code they are built on
    alias smart_core_function function unless method_defined?(:smart_core_function)
    def function(move)
      return ::KIFER.pif_function(move)
    rescue StandardError
      return smart_core_function(move)
    end

    alias smart_core_stage stage unless method_defined?(:smart_core_stage)
    def stage(battler, stat)
      return 0 if KIFERCompat.bleeding?(battler)     # a bleeder's stages count as 0
      return smart_core_stage(battler, stat)
    end

    alias smart_core_setup_wasted? setup_wasted? unless method_defined?(:smart_core_setup_wasted?)
    def setup_wasted?(battle, user)
      return true if KIFERCompat.bleeding?(user)
      if KIFERCompat.fog?(battle) && !user.pbHasType?(:GHOST) && !user.pbHasType?(:PSYCHIC)
        return true
      end
      return smart_core_setup_wasted?(battle, user)
    end

    alias smart_core_debuff_wasted? debuff_wasted? unless method_defined?(:smart_core_debuff_wasted?)
    def debuff_wasted?(foe)
      return true if KIFERCompat.bleeding?(foe)
      return smart_core_debuff_wasted?(foe)
    end

    alias smart_core_cannot_switch? cannot_switch? unless method_defined?(:smart_core_cannot_switch?)
    def cannot_switch?(battle, battler)
      return true if KIFERCompat.stuck?(battler, battle)   # fear traps it
      return smart_core_cannot_switch?(battle, battler)
    end

    alias smart_core_extra_switch_reason extra_switch_reason unless method_defined?(:smart_core_extra_switch_reason)
    def extra_switch_reason(ai, battle, me, best_me, worth, pct)
      # Frostbite halves special moves, like burn does physical (Guts and
      # Determination are not hurt by it)
      if KIFERCompat.frostbitten?(me) && best_me[3] == "special" && worth && pct < 50 &&
         !me.hasActiveAbility?([:GUTS, :DETERMINATION])
        return "frostbitten special attacker"
      end
      return smart_core_extra_switch_reason(ai, battle, me, best_me, worth, pct)
    end
  end
end
