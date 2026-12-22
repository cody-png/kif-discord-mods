#===============================================================================
# Smarter AI - smart switching (rule 3)
#   Decides WHEN to switch. DemICE's own chooser still decides who comes in and
#   cancels the switch if nobody is a better matchup.
#===============================================================================

module SmartAI
  #=============================================================================
  # Smart switching: should this Pokemon be forced to look for a switch?
  #=============================================================================
  def self.smart_switch?(ai, battle, idx)
    return false if battle.wildBattle?
    me = battle.battlers[idx]
    return false if !me || me.fainted? || me.turnCount <= 0   # not on its first turn
    return false if cannot_switch?(battle, me)                # trapped
    opp = me.pbDirectOpposing(true)
    return false if !opp || opp.fainted? || opp.hp <= 0
    cd = battle.instance_variable_get(:@smart_switch_cd)
    last = cd ? cd[idx & 1] : nil
    return false if last && battle.turnCount - last < SWITCH_COOLDOWN

    best_me  = ai.bestMoveVsTarget(me, opp, 100)    # [maxdam, move, prio dmg, phys/spec]
    best_opp = ai.bestMoveVsTarget(opp, me, 100)
    aspeed = ai.pbRoughStat(me, :SPEED, 100)
    ospeed = ai.pbRoughStat(opp, :SPEED, 100)
    trick  = battle.field.effects[PBEffects::TrickRoom] > 0
    opp_prio_ko = best_opp[2] > 0 && best_opp[2] >= me.hp
    we_first    = ((aspeed > ospeed) ^ trick) && !opp_prio_ko
    our_prio_ko = best_me[2] > 0 && best_me[2] >= opp.hp
    # If we win the exchange, stay in
    return false if (best_me[0] >= opp.hp && we_first) || our_prio_ko

    # a) Doomed: foe moves first and KOs us
    foe_ko = opp_prio_ko
    if !foe_ko && best_opp[1]
      foe_ko = !ai.targetSurvivesMove(best_opp[1], opp, me)
    end
    if foe_ko && !we_first
      log_switch(me, "foe moves first and KOs it")
      return true
    end

    worth = me.hp > me.totalhp * WORTH_SAVING
    pct   = best_me[0] * 100.0 / opp.hp
    stat  = (best_me[3] == "physical") ? :ATTACK : ((best_me[3] == "special") ? :SPECIAL_ATTACK : nil)

    # b) Crippled attacking stat
    if stat && worth && pct < 50 && stage(me, stat) <= CRIPPLED_STAGE &&
       switch_chance?(battle, me, :crippled, SWITCH_CRIPPLED_CHANCE)
      log_switch(me, "#{stat} at #{stage(me, stat)}")
      return true
    end

    # c) Burned physical attacker (Facade / Guts / Magic Guard excepted)
    if me.status == :BURN && best_me[3] == "physical" && worth && pct < 50 &&
       !me.hasActiveAbility?([:GUTS, :MAGICGUARD]) &&
       !(best_me[1] && function(best_me[1]) == "07E") &&
       switch_chance?(battle, me, :burn, SWITCH_BURN_CHANCE)
      log_switch(me, "burned physical attacker")
      return true
    end

    # c) Badly poisoned for a while (Poison Heal / Magic Guard excepted)
    if me.status == :POISON && me.effects[PBEffects::Toxic] >= TOXIC_TICKS &&
       me.hp > me.totalhp / 3 && !me.hasActiveAbility?([:POISONHEAL, :MAGICGUARD]) &&
       switch_chance?(battle, me, :toxic, SWITCH_TOXIC_CHANCE)
      log_switch(me, "badly poisoned for #{me.effects[PBEffects::Toxic]} ticks")
      return true
    end

    # d) anything an add-on (Elite Redux) wants
    reason = extra_switch_reason(ai, battle, me, best_me, worth, pct)
    if reason && switch_chance?(battle, me, :extra, SWITCH_EXTRA_CHANCE)
      log_switch(me, reason)
      return true
    end
    return false
  end

  #=============================================================================
  # Perish Song (and Perish Body): count 1 means it faints at the end of this turn.
  # DemICE already sets "should switch" at that count, but then cancels the
  # switch whenever its chooser rates the CURRENT Pokemon as the best matchup,
  # and the chooser doesn't know that Pokemon is about to die. This picks the
  # best OTHER Pokemon with DemICE's own chooser and registers the switch.
  #=============================================================================
  def self.perish_doomed?(battle, idx)
    me = battle.battlers[idx]
    return false if !me || me.fainted?
    return me.effects[PBEffects::PerishSong] == 1
  end

  def self.perish_switch(ai, battle, idx)
    return false if battle.wildBattle? || !perish_doomed?(battle, idx)
    me = battle.battlers[idx]
    return false if cannot_switch?(battle, me) || !battle.pbCanSwitch?(idx)
    party = battle.pbParty(idx)
    return false if party.length <= 1
    others = []
    party.each_index { |i| others.push(i) if i != me.pokemonIndex && battle.pbCanHardSwitchLax?(idx, i) }
    return false if others.empty?
    choice = others[0]
    if ai.respond_to?(:pbChooseBestNewEnemy)
      pick = ai.pbChooseBestNewEnemy(idx, party, others, false, -1)
      pick = pick[0] if pick.is_a?(Array)
      choice = pick if pick.is_a?(Integer) && others.include?(pick)
    end
    return false if !battle.pbRegisterSwitch(idx, choice)
    log_switch(me, "perish count 1, it faints at the end of the turn")
    return true
  end

  def self.note_switch(battle, idx)
    cd = battle.instance_variable_get(:@smart_switch_cd) || {}
    cd[idx & 1] = battle.turnCount
    battle.instance_variable_set(:@smart_switch_cd, cd)
  end


  def self.log_switch(me, why)
    return if !$DEBUG
    echo("\n[SmartAI] #{me.name} wants to switch: #{why}\n")
  end
end
