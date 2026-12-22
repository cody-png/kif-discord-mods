#===============================================================================
# AlphaDefeatCatch.rb
# Wild alphas can't be caught while they're still standing. Defeat one and you
# get a limited number of throws at it afterwards (raid-den style).
#
# Load AFTER Core/AlphaRaids.rb - it aliases pbWildBattleCore and pbCaptureCalc.
#===============================================================================

module AlphaDefeatCatch
  FALLBACK_CHANCE = 50    # % per throw if the engine's capture calc errors out
  # Throw count and catch-rate floor come from AlphaSettings
  # (:alpha_catch_throws, :alpha_min_catch_rate).

  @pending = nil
  class << self
    attr_accessor :pending   # [battle, [defeated alpha Pokemon]] from the last fight
  end

  def self.enabled?
    return AlphaSettings.bool(:alpha_defeat_to_catch)
  end

  def self.owned_balls
    balls = []
    GameData::Item.each do |item|
      balls.push(item.id) if item.is_poke_ball? && $PokemonBag.pbHasItem?(item.id)
    end
    return balls
  end

  def self.choose_ball
    ret = nil
    pbFadeOutIn {
      scene  = PokemonBag_Scene.new
      screen = PokemonBagScreen.new(scene, $PokemonBag)
      ret    = screen.pbChooseItemScreen(proc { |item| GameData::Item.get(item).is_poke_ball? })
    }
    return ret
  end

  # Uses the engine's own capture calc (so ball effects and your 0.8 alpha
  # penalty in the core file still apply). 4 = caught, 0-3 = shakes.
  def self.shakes_for(battle, pkmn, ball)
    battler = battle.battlers.find { |b| b && b.pokemon.equal?(pkmn) }
    rate    = [pkmn.species_data.catch_rate, AlphaSettings.int(:alpha_min_catch_rate)].max
    return battle.pbCaptureCalc(pkmn, battler, rate, ball)
  rescue => e
    echoln("[AlphaDefeatCatch] capture calc failed: #{e.class}: #{e.message}")
    return (rand(100) < FALLBACK_CHANCE) ? 4 : rand(4)
  end

  def self.finish_catch(battle, pkmn, ball)
    pbMEPlay("Battle capture success") rescue nil
    pbMessage(_INTL("Gotcha! {1} was caught!", pkmn.name))
    begin
      BallHandlers.onCatch(ball, battle, pkmn)   # wipes alpha item + special ball effects
    rescue => e
      echoln("[AlphaDefeatCatch] onCatch failed: #{e.class}: #{e.message}")
    end
    pkmn.heal
    pkmn.poke_ball = ball
    if defined?(pbNicknameAndStore)
      pbNicknameAndStore(pkmn)
    else
      pbStorePokemon(pkmn)
    end
    return true
  end

  def self.offer_catch(battle, pkmn)
    name = pkmn.name
    pbMessage(_INTL("The alpha {1} has been subdued!", name))
    if $Trainer.party_full? && $PokemonStorage.full?
      pbMessage(_INTL("There's no room left to take it with you..."))
      return false
    end
    if owned_balls.empty?
      pbMessage(_INTL("But you have no Poké Balls to catch it with."))
      return false
    end
    return false if !pbConfirmMessage(_INTL("Try to catch it? You get {1} throws.", AlphaSettings.int(:alpha_catch_throws)))
    throws_left = AlphaSettings.int(:alpha_catch_throws)
    while throws_left > 0
      ball = choose_ball
      if ball.nil?
        break if pbConfirmMessage(_INTL("Let the alpha {1} go?", name))
        next
      end
      $PokemonBag.pbDeleteItem(ball)
      throws_left -= 1
      pbMessage(_INTL("{1} threw a {2}!", $Trainer.name, GameData::Item.get(ball).name))
      shakes = shakes_for(battle, pkmn, ball)
      return finish_catch(battle, pkmn, ball) if shakes == 4
      case shakes
      when 0 then pbMessage(_INTL("Oh no! It broke free!"))
      when 1 then pbMessage(_INTL("Aww! It appeared to be caught!"))
      when 2 then pbMessage(_INTL("Aargh! Almost had it!"))
      else        pbMessage(_INTL("Gah! It was so close, too!"))
      end
      break if throws_left <= 0 || owned_balls.empty?
    end
    pbMessage(_INTL("The alpha {1} got away...", name))
    return false
  end

  def self.run(decision, outcomeVar)
    data = @pending
    @pending = nil
    return decision if data.nil? || ![1, 4].include?(decision)
    battle, alphas = data
    caught = false
    alphas.each { |pkmn| caught = true if offer_catch(battle, pkmn) }
    return decision if !caught
    pbSet(outcomeVar, 4)
    return 4
  rescue => e
    echoln("[AlphaDefeatCatch] catch window failed: #{e.class}: #{e.message}")
    return decision
  end
end

#-------------------------------------------------------------------------------
# During the fight: block balls on a standing alpha
#-------------------------------------------------------------------------------
class PokeBattle_Battle
  alias alpha_defeat_pbStartBattle pbStartBattle
  def pbStartBattle
    if AlphaDefeatCatch.enabled? && wildBattle? && @party2.any? { |p| p && p.alpha? }
      @alpha_defeat_to_catch = true
      # Engine-level block (no wasted ball) when the alpha is the only foe.
      # With escorts we leave balls enabled so escorts stay catchable; the
      # pbCaptureCalc guard below covers throws at the alpha.
      @disablePokeBalls = true if @party2.all? { |p| p && p.alpha? }
    end
    decision = alpha_defeat_pbStartBattle
    if @alpha_defeat_to_catch && [1, 4].include?(decision)
      alphas = @party2.select { |p| p && p.alpha? && p.fainted? }
      AlphaDefeatCatch.pending = [self, alphas] if !alphas.empty?
    end
    return decision
  end
end

# Safety net: a throw at a living alpha always breaks free instantly.
module PokeBattle_BattleCommon
  alias alpha_defeat_pbCaptureCalc pbCaptureCalc
  def pbCaptureCalc(pkmn, battler, catch_rate, ball)
    if @alpha_defeat_to_catch && pkmn.alpha? && battler && !battler.fainted?
      return 0
    end
    return alpha_defeat_pbCaptureCalc(pkmn, battler, catch_rate, ball)
  end
end

#-------------------------------------------------------------------------------
# After the fight: the catch window
#-------------------------------------------------------------------------------
alias alpha_defeat_pbWildBattleCore pbWildBattleCore
def pbWildBattleCore(*args)
  outcomeVar = (($PokemonTemp.battleRules["outcomeVar"] || 1) rescue 1)
  AlphaDefeatCatch.pending = nil
  decision = alpha_defeat_pbWildBattleCore(*args)
  return AlphaDefeatCatch.run(decision, outcomeVar)
end
