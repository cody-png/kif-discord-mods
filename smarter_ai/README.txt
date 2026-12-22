# Smarter AI

Trainer AI fixes for **DemICE's AI**, the AI KIF trainers use. Works on its own and with **KIF: Elite Redux**.
Trainer battles only; wild battles are untouched. Designed to complement HardMode: each mod works alone, but together they provide a more varied challenge. Nothing is overwritten (everything is an alias), and an error
inside the mod falls back to the original answer. While PIF's own AI is selected in the options, it does nothing.

## What it changes

**Attacks**
- **Surer KOs.** DemICE scores every move it thinks is lethal the same, so a barely-lethal move ties with an
  overkill and gets picked half the time. A move is a *sure KO* when 90% of its estimated damage still covers the
  foe's HP (Focus Sash / Sturdy / Multiscale / Shadow Shield at full HP are accounted for). Sure KOs get a bonus
  that grows with the overkill; "lethal" moves that aren't sure get a penalty.
- **Take the KO.** If a sure KO moves first (faster, or priority against a foe with no KO priority), status moves
  are capped so the AI attacks instead of healing or setting up. Fake Out family moves only count on the first turn.

**Setup and debuff moves**
- **Setup over weak attacks.** If the best attack deals under 25% of the foe's HP and DemICE already likes the
  setup move, the setup move is lifted just above that weak attack. Debuffs (Growl, Screech, Charm, Fake Tears,
  Scary Face...) get the same, slightly lower, and only when the lowered stat matters.
- **No setup against Unaware.** Offence- and defence-only boosts score 0; moves that also raise Speed (Dragon
  Dance, Quiver Dance, Shell Smash...) are scored down instead. Mold Breaker users are exempt for offence-only moves.
- **No setup when it can't pay off.** Scored down as HP falls (full strength at 75%+, x0.15 near 0), and 0 when
  the foe's best move KOs in two hits. Defensive boosts are exempt from the two-hit rule.
- **Stop over-boosting.** A stat already at +2 or more scores the setup move x0.6 so a real attack wins.

**Recovery**
- **No healing that would never happen.** If the foe moves first and its best move KOs, recovery moves score 0
  (DemICE treated the heal as if it landed first). Prankster / Triage heals are exempt.

**Decision variety**
- Near-equal move scores receive a small, cached +/-8% variation. Repeated evaluations of the same move keep
  the same adjusted score during that decision. Sure KOs and the take-the-KO rule are protected.
- Each trainer receives one battle style for the whole battle: aggressive (slight attack preference), tactical
  (slight useful setup/debuff preference), balanced, or opportunistic (more score variation).

**Switching** (DemICE's chooser still decides who comes in, and cancels the switch if nobody is better)
- **Doomed:** the foe moves first and KOs it, and it can't KO first; this emergency switch remains reliable.
- **Crippled / status:** softer switch reasons use cached chances instead of triggering every time, so the AI
  sometimes stays in and fights rather than always retreating.
- **Perish Song / Perish Body:** at perish count 1 it switches to the best *other* Pokemon. DemICE already tries
  this but cancels the switch when its chooser rates the doomed Pokemon as the best matchup.
- Never on a Pokemon's first turn out (except perish), never if it wins the exchange, at most one smart switch
  per side every 3 turns.

## KIF: Elite Redux

`mod.json` asks to load after `kif_er`. The Elite Redux support (`scripts/040_KIFER.rb`) is only loaded when
`KIFER::LOADED` exists, checked at startup and again on the first AI call in case it loaded later. Without Elite
Redux none of it exists. It adds:
- **Innates** need nothing: `hasActiveAbility?` already counts them, so Unaware, Sturdy, Multiscale... just work.
- **Changed moves:** Astonish (a Fake Out clone) and other re-coded attacks are read through `KIFER.pif_function`.
- **Bleeding:** stat stages count as 0, so no setup lifts or "already boosted" checks on a bleeder, and no debuff
  lifts against a bleeding foe.
- **Fog:** no setup lifts for a non-Ghost, non-Psychic user (the boosts wear off).
- **Fear:** an afraid Pokemon never tries to smart-switch.
- **Frostbite:** a frostbitten special attacker is a reason to switch (like burn), unless Guts / Determination.
- **New moves:** Meditate, Sharpen, Mystic Dance, Victory Dance, No Retreat, Clangorous Soul, Take Heart, Fillet
  Away, Milk Drink / Soft-Boiled, Swallow, Smokescreen and Kinesis are in the setup / recovery / debuff tables.

## Tuning

Every number is a constant at the top of `scripts/001_Core.rb`. Turn on debug mode ($DEBUG) and each change is
printed to the console: `[SmartAI] Swords Dance: 250 -> 0 (... ; foe has Unaware)`.

## Files

```
main.rb              loads everything, in order
scripts/001_Core.rb      numbers, tables, extension points, logging
scripts/010_Damage.rb    sure-KO check
scripts/020_Status.rb    setup, debuff, recovery, Unaware, low HP, two-hit KO
scripts/030_Switching.rb smart switching, Perish Song
scripts/040_KIFER.rb     Elite Redux support (loaded only when Elite Redux is on)
scripts/090_Hooks.rb     the two aliases on PokeBattle_AI
```
