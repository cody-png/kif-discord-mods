#===============================================================================
# Smarter AI - hooks
#   Aliases on PokeBattle_AI#pbGetMoveScore and #pbEnemyShouldWithdrawEx?.
#   Nothing is overwritten. A hook is skipped (and logged) if a method it needs
#   is missing. While PIF's own AI is selected nothing here changes a score, and
#   an error inside the mod falls back to the original answer.
#===============================================================================
if defined?(PokeBattle_AI)
  needed = [:pbGetMoveScore, :bestMoveVsTarget, :pbRoughDamage, :pbRoughStat, :targetSurvivesMove]
  missing = needed.reject { |m| PokeBattle_AI.method_defined?(m) }
  if !missing.empty?
    SmartAI.sys_log("move scoring not installed: PokeBattle_AI lacks #{missing.join(', ')}")
  else
    class PokeBattle_AI
      unless method_defined?(:smart_orig_pbGetMoveScore)
        alias smart_orig_pbGetMoveScore pbGetMoveScore
        def pbGetMoveScore(move, user, target, skill = 100)
          score = smart_orig_pbGetMoveScore(move, user, target, skill)
          return score if !score || score <= 0
          SmartAI.load_compat
          return score if !SmartAI.demice_active?
          begin
            if move.damagingMove?
              result = SmartAI.refine_damage_score(self, @battle, score, move, user, target)
            else
              result = smart_status_score(move, user, target, score)
              result = SmartAI.status_cap(self, @battle, result, move, user)
            end
            return SmartAI.varied_score(self, @battle, result, move, user, target)
          rescue => e
            SmartAI.report(e)
            return score
          end
        end

        # Everything that changes the score of a status move
        def smart_status_score(move, user, target, score)
          rec = SmartAI.recovery_adjust(self, @battle, score, move, user, target)
          return rec if !rec.nil?
          unaware = SmartAI.unaware_adjust(self, @battle, score, move, user, target)
          return unaware if !unaware.nil?
          hp_mult = 1.0
          if !@battle.wildBattle? && SmartAI.self_boost_move?(move, user, target)
            if !SmartAI::DEFENSIVE_SETUP.include?(move.function) && SmartAI.two_hit_ko?(self, user)
              SmartAI.log(move, score, 0, 0, "foe KOs in two hits, no time to set up")
              return 0
            end
            hp_mult = SmartAI.hp_mult(user)
            if hp_mult < 1.0
              SmartAI.log(move, score, score * hp_mult, 0, "low HP (x#{hp_mult.round(2)})")
              score = score * hp_mult
            end
          end
          if SmartAI.setup_move?(move, user, target)
            return SmartAI.adjust(self, @battle, score, move, user, hp_mult)
          elsif SmartAI.debuff_move?(move, user, target)
            return SmartAI.adjust_debuff(self, @battle, score, move, user, target)
          end
          return score
        end
      end
    end
    SmartAI.sys_log("move scoring installed")
  end

  missing = [:pbEnemyShouldWithdrawEx?, :bestMoveVsTarget, :pbRoughStat, :targetSurvivesMove].reject { |m| PokeBattle_AI.method_defined?(m) }
  if !missing.empty?
    SmartAI.sys_log("smart switching not installed: PokeBattle_AI lacks #{missing.join(', ')}")
  else
    class PokeBattle_AI
      unless method_defined?(:smart_orig_pbEnemyShouldWithdrawEx?)
        alias smart_orig_pbEnemyShouldWithdrawEx? pbEnemyShouldWithdrawEx?
        def pbEnemyShouldWithdrawEx?(idxBattler, forceSwitch)
          smart = false
          if !forceSwitch
            begin
              SmartAI.load_compat
              smart = SmartAI.demice_active? && SmartAI.smart_switch?(self, @battle, idxBattler)
            rescue => e
              SmartAI.report(e)
              smart = false
            end
          end
          # forceSwitch = true makes DemICE pick the best replacement itself and
          # cancel the switch if nobody is a better matchup than the current mon.
          result = smart_orig_pbEnemyShouldWithdrawEx?(idxBattler, forceSwitch || smart)
          SmartAI.note_switch(@battle, idxBattler) if smart && result
          # Perish count 1: DemICE may have cancelled the switch (see 030_Switching.rb)
          if !result
            begin
              result = SmartAI.perish_switch(self, @battle, idxBattler) if SmartAI.demice_active?
            rescue => e
              SmartAI.report(e)
            end
          end
          return result
        end
      end
    end
    SmartAI.sys_log("smart switching installed")
  end
else
  SmartAI.sys_log("PokeBattle_AI not found; nothing installed")
end
