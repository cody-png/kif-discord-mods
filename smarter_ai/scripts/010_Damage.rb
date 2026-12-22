#===============================================================================
# Smarter AI - sturdier KO check for attacking moves (rules 7 and 9 helper)
#   DemICE scores every move it thinks is lethal the same, so a barely-lethal move
#   ties with an overkill. A move is a SURE KO when 90% of its estimated damage still
#   covers the foe's HP. Sure KOs get a bonus; shaky 'lethal' moves get a penalty.
#===============================================================================

module SmartAI
  # [estimated damage, margin]; margin >= 0 means a SURE KO (90% of the estimate
  # still covers the foe's HP, after Focus Sash / Sturdy / Multiscale at full HP).
  # margin is nil when the move can't be a sure KO.
  def self.ko_estimate(ai, move, user, target)
    return nil if !move || !move.damagingMove? || !target || target.fainted? || target.hp <= 0
    return nil if KO_SKIP_FUNCTIONS.include?(function(move))
    dmg = ai.pbRoughDamage(move, user, target, 100)
    return nil if dmg.nil? || dmg <= 0
    full = (target.hp == target.totalhp)
    if full && !move.multiHitMove? &&
       (target.hasActiveItem?(:FOCUSSASH) || target.hasActiveAbility?(:STURDY))
      return [dmg, nil]                       # survives a one-hit KO at 1 HP
    end
    eff = dmg.to_f
    eff *= 0.5 if full && (target.hasActiveAbility?(:MULTISCALE) || target.hasActiveAbility?(:SHADOWSHIELD))
    return [dmg, eff * KO_SAFETY / target.hp - 1.0]
  end

  # Adjust a damaging move's score by how sure its KO is. Returns the new score.
  def self.refine_damage_score(ai, battle, score, move, user, target)
    return score if battle.wildBattle?
    est = ko_estimate(ai, move, user, target)
    return score if est.nil?
    dmg, margin = est
    demice_lethal = dmg * 100.0 / target.hp > 100          # DemICE's own test
    if !margin.nil? && margin >= 0
      bonus = KO_BONUS_BASE + [margin * KO_BONUS_MARGIN, KO_BONUS_MARGIN].min
      log(move, score, score + bonus, dmg * 100.0 / target.hp, "sure KO")
      return score + bonus
    end
    return penalize_shaky(move, score, dmg, target, demice_lethal, "KO not guaranteed")
  end

  def self.penalize_shaky(move, score, dmg, target, demice_lethal, why)
    return score if !demice_lethal
    log(move, score, score - SHAKY_KO_PENALTY, dmg * 100.0 / target.hp, why)
    return score - SHAKY_KO_PENALTY
  end

  # Does the user have a sure-KO move that also moves first? (cached per decision)
  def self.first_ko_available?(ai, battle, user, foe)
    key = [battle.turnCount, user.index, foe.index, user.hp, foe.hp]
    cache = ai.instance_variable_get(:@smart_ko_cache)
    cache = {} if !cache || ai.instance_variable_get(:@smart_ko_turn) != battle.turnCount
    ai.instance_variable_set(:@smart_ko_cache, cache)
    ai.instance_variable_set(:@smart_ko_turn, battle.turnCount)
    return cache[key] if cache.key?(key)

    best_opp = ai.bestMoveVsTarget(foe, user, 100)
    foe_prio_ko = best_opp[2] > 0 && best_opp[2] >= user.hp
    trick  = battle.field.effects[PBEffects::TrickRoom] > 0
    faster = (ai.pbRoughStat(user, :SPEED, 100) > ai.pbRoughStat(foe, :SPEED, 100)) ^ trick
    found = false
    user.moves.each_with_index do |m, i|
      next if !m || !m.damagingMove?
      next if !battle.pbCanChooseMove?(user.index, i, false)
      next if first_turn_only?(m) && user.turnCount > 0       # Fake Out clones fail later
      est = ko_estimate(ai, m, user, foe)
      next if est.nil? || est[1].nil? || est[1] < 0
      first = (m.priority > 0) ? !foe_prio_ko : (faster && !foe_prio_ko)
      if first
        found = true
        break
      end
    end
    cache[key] = found
    return found
  end
end
