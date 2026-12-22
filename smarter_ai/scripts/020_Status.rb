#===============================================================================
# Smarter AI - status moves: setup, debuffs, recovery, Unaware, low HP, two-hit KO
#   Rules 1, 2, 4, 5, 6, 8 and 9. See README.md for what each one does.
#===============================================================================

module SmartAI
  def self.setup_move?(move, user, target)
    return false if !move || !move.statusMove?
    return false if !SETUP_STATS.key?(move.function)
    return false if !target || target.index != user.index   # self-targeted only
    return true
  end

  # Every move that raises the user's own stats (setup of any kind)
  def self.self_boost_codes
    return (SETUP_STATS.keys + UNAWARE_USELESS + UNAWARE_MIXED + ["030", "031", "037"]).uniq
  end

  def self.self_boost_move?(move, user, target)
    return false if !move || !move.statusMove?
    return false if !target || target.index != user.index
    return self_boost_codes.include?(move.function)
  end

  # Rule 8. Returns 0 when a recovery move is pointless, nil when not applicable.
  def self.recovery_adjust(ai, battle, score, move, user, target)
    return nil if !move || !move.statusMove? || !RECOVERY_CODES.include?(move.function)
    return nil if battle.wildBattle? || !target || target.index != user.index
    foe = user.pbDirectOpposing(true)
    return nil if !foe || foe.fainted? || foe.hp <= 0
    best  = ai.bestMoveVsTarget(foe, user, 100)             # [maxdam, move, prio dmg, ...]
    trick = battle.field.effects[PBEffects::TrickRoom] > 0
    faster = (ai.pbRoughStat(user, :SPEED, 100) > ai.pbRoughStat(foe, :SPEED, 100)) ^ trick
    fast_heal = faster || user.hasActiveAbility?(:PRANKSTER) || user.hasActiveAbility?(:TRIAGE)
    prio_ko   = best[2] > 0 && best[2] >= user.hp
    dies      = prio_ko || (best[1] ? !ai.targetSurvivesMove(best[1], foe, user) : false)
    foe_first = !fast_heal || prio_ko
    return nil if !(dies && foe_first)
    log(move, score, 0, 0, "foe moves first and KOs, heal would never happen")
    return 0
  end

  # Rule 9. Cap every status move when a sure KO is available and moves first.
  def self.status_cap(ai, battle, score, move, user)
    return score if score <= KO_FIRST_STATUS_CAP || !move || !move.statusMove?
    return score if battle.wildBattle?
    foe = user.pbDirectOpposing(true)
    return score if !foe || foe.fainted? || foe.hp <= 0
    return score if !first_ko_available?(ai, battle, user, foe)
    log(move, score, KO_FIRST_STATUS_CAP, 0, "a sure KO moves first, attack instead")
    return KO_FIRST_STATUS_CAP
  end

  # True when the foe's best move KOs the user in two hits or fewer
  def self.two_hit_ko?(ai, user)
    foe = user.pbDirectOpposing(true)
    return false if !foe || foe.fainted?
    best = ai.bestMoveVsTarget(foe, user, 100)      # [maxdam, move, prio dmg, ...]
    dmg  = [best[0], best[2]].max
    return false if dmg <= 0
    return dmg * 2 >= user.hp
  end

  # 1.0 at SETUP_FULL_HP or more, falling linearly to SETUP_MIN_MULT at 0 HP
  def self.hp_mult(user)
    return 1.0 if user.totalhp <= 0
    frac = user.hp.to_f / user.totalhp
    return 1.0 if frac >= SETUP_FULL_HP
    return [frac / SETUP_FULL_HP, SETUP_MIN_MULT].max
  end

  # Returns the new score, or nil when this rule doesn't apply.
  def self.unaware_adjust(ai, battle, score, move, user, target)
    return nil if !move || !move.statusMove?
    code  = move.function
    mixed = UNAWARE_MIXED.include?(code)
    return nil if !mixed && !UNAWARE_USELESS.include?(code)
    return nil if battle.wildBattle?
    return nil if !target || target.index != user.index        # setup targets self
    foe = user.pbDirectOpposing(true)
    return nil if !foe || foe.fainted? || !foe.hasActiveAbility?(:UNAWARE)
    # Mold Breaker ignores Unaware when our offence is what matters
    return nil if UNAWARE_OFFENSE_ONLY.include?(code) && ai.moldbroken(user, foe)
    new_score = mixed ? score * UNAWARE_MIXED_MULT : 0
    log(move, score, new_score, 0, "foe has Unaware")
    return new_score
  end

  def self.debuff_move?(move, user, target)
    return false if !move || !move.statusMove?
    return false if !DEBUFF_STATS.key?(move.function)
    return false if !target || target.index == user.index
    return (target.index & 1) != (user.index & 1)          # opposing side only
  end

  # Does lowering these stats on the foe change how this fight plays out?
  def self.debuff_relevant?(ai, battle, user, foe, stats)
    trick = battle.field.effects[PBEffects::TrickRoom] > 0
    return stats.any? do |st|
      case st
      when :ATTACK          then foe.attack >= foe.spatk
      when :SPECIAL_ATTACK  then foe.spatk > foe.attack
      when :DEFENSE         then relevant?(user, [:ATTACK])
      when :SPECIAL_DEFENSE then relevant?(user, [:SPECIAL_ATTACK])
      when :SPEED
        (ai.pbRoughStat(foe, :SPEED, 100) > ai.pbRoughStat(user, :SPEED, 100)) ^ trick
      when :ACCURACY        then true
      else false
      end
    end
  end

  def self.adjust_debuff(ai, battle, score, move, user, foe)
    return score if battle.wildBattle?
    return score if !foe || foe.fainted? || foe.hp <= 0
    stats  = DEBUFF_STATS[move.function]
    best   = ai.bestMoveVsTarget(user, foe, 100)
    pct    = best[0] * 100.0 / foe.hp
    capped = stats.all? { |st| stage(foe, st) <= -STAGE_CAP }

    if pct < INEFFECTIVE_PCT
      return score if capped || score < DEBUFF_VIABLE_MIN
      return score if debuff_wasted?(foe)           # the foe's stages don't count
      return score if !debuff_relevant?(ai, battle, user, foe, stats)
      floor = DAMAGE_BASELINE + pct + MARGIN - DEBUFF_FLOOR_PENALTY
      if floor > score
        log(move, score, floor, pct, "debuff preferred over weak attacks")
        return floor
      end
      return score
    end

    if capped
      new_score = score * OVERBOOST_MULT
      log(move, score, new_score, pct, "foe's stat already lowered, attack instead")
      return new_score
    end
    return score
  end

  # Does the user have an attack that the raised stat would actually power up?
  def self.relevant?(user, stats)
    phys = stats.include?(:ATTACK)
    spec = stats.include?(:SPECIAL_ATTACK)
    found = false
    user.eachMove do |m|
      next if !m.damagingMove? || m.baseDamage <= 0
      found = true if phys && m.physicalMove?(m.type)
      found = true if spec && m.specialMove?(m.type)
    end
    return found
  end

  def self.adjust(ai, battle, score, move, user, hp_mult = 1.0)
    return score if battle.wildBattle?
    stats = SETUP_STATS[move.function]
    opp = user.pbDirectOpposing(true)
    return score if !opp || opp.fainted? || opp.hp <= 0
    best   = ai.bestMoveVsTarget(user, opp, 100)   # [maxdam, move, prio, phys/spec]
    pct    = best[0] * 100.0 / opp.hp
    capped = stats.all? { |s| stage(user, s) >= STAGE_CAP }

    if pct < INEFFECTIVE_PCT
      return score if capped                       # already boosted enough
      return score if setup_wasted?(battle, user)  # stats can't stick (fog, bleeding...)
      return score if score < VIABLE_MIN           # DemICE thinks it's unsafe/useless
      return score if !relevant?(user, stats)      # nothing to power up
      floor = (DAMAGE_BASELINE + pct + MARGIN) * hp_mult
      if floor > score
        log(move, score, floor, pct, "preferred over weak attacks")
        return floor
      end
      return score
    end

    if capped
      new_score = score * OVERBOOST_MULT
      log(move, score, new_score, pct, "already boosted, attack instead")
      return new_score
    end
    return score
  end
end
