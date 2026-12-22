#===============================================================================
# AlphaSettings.rb
# Central definitions + accessors for the in-game / mod.json settings added on
# top of the three registered in Core/AlphaRaids.rb (encounter chance, trainer
# alphas, trainer alpha chance). Load this FIRST.
#
#   AlphaSettings.int(:alpha_stat_boost)    -> Integer, clamped to min/max
#   AlphaSettings.bool(:alpha_mid_evolve)   -> true/false
#
# Lookup order: ModSettingsMenu -> $mod_manager_settings -> default below.
# Keep these keys, ranges and defaults in sync with mod.json / settings.json.
#===============================================================================

module AlphaSettings
  MOD_ID = "alpha_encounters"

  DEFS = {
    # ---- Encounters ---------------------------------------------------------
    :alpha_evolved_form_chance => { name: "Alpha Evolved Form Chance", type: :int, min: 0, max: 100, default: 5,
      category: "Encounters", description: "Chance a wild alpha spawns as an evolved form (%)" },
    :alpha_escort_chance => { name: "Alpha Escort Chance", type: :int, min: 0, max: 100, default: 20,
      category: "Encounters", description: "Chance a wild alpha spawns with an escort (%)" },
    :alpha_escort_second_chance => { name: "Second Escort Chance", type: :int, min: 0, max: 100, default: 10,
      category: "Encounters", description: "Chance of a second escort, if the first spawned (%)" },
    # ---- Catching -----------------------------------------------------------
    :alpha_defeat_to_catch => { name: "Defeat Alphas to Catch", type: :bool, default: true,
      category: "Difficulty", description: "Wild alphas must be defeated before you can try to catch them" },
    :alpha_catch_throws => { name: "Alpha Catch Throws", type: :int, min: 1, max: 10, default: 3,
      category: "Difficulty", description: "Ball throws you get after defeating an alpha" },
    :alpha_min_catch_rate => { name: "Alpha Min Catch Rate", type: :int, min: 1, max: 255, default: 100,
      category: "Difficulty", description: "Minimum species catch rate used for those throws" },
    # ---- Alpha power --------------------------------------------------------
    :alpha_stat_boost => { name: "Alpha Stat Boost", type: :int, min: 0, max: 100, default: 25,
      category: "Difficulty", description: "Base stat boost for alphas (%)" },
    :alpha_hp_boost => { name: "Alpha HP Boost", type: :int, min: 0, max: 100, default: 45,
      category: "Difficulty", description: "Base HP boost for alphas (%)" },
    :alpha_natural_adaptability => { name: "Alpha Natural Adaptability", type: :bool, default: true,
      category: "Difficulty", description: "Alpha STAB moves hit harder (2x instead of 1.5x)" },
    :alpha_weak_technician => { name: "Alpha Weak Technician", type: :bool, default: true,
      category: "Difficulty", description: "Alpha moves with 60 BP or less get a 1.2x boost" },
    :alpha_mid_evolve => { name: "Alpha Mid-Battle Evolution", type: :bool, default: true,
      category: "Difficulty", description: "Wild alphas can evolve mid-battle when low on HP" }
  }.freeze

  def self.raw(key)
    v = nil
    v = ModSettingsMenu.get(key) if defined?(ModSettingsMenu)
    if v.nil? && defined?($mod_manager_settings) && $mod_manager_settings
      v = ($mod_manager_settings[MOD_ID][key.to_s] rescue nil)
    end
    v = DEFS[key][:default] if v.nil?
    return v
  end

  def self.int(key)
    d = DEFS[key]
    return raw(key).to_i.clamp(d[:min], d[:max])
  end

  def self.bool(key)
    v = raw(key)
    return v == true || v == 1 || v == "true" || v == "1"
  end

  if defined?(ModSettingsMenu)
    DEFS.each do |key, d|
      if d[:type] == :bool
        ModSettingsMenu.register(key, { name: d[:name], type: :toggle, default: d[:default] ? 1 : 0,
                                        description: d[:description], category: d[:category] })
      else
        ModSettingsMenu.register(key, { name: d[:name], type: :slider, min: d[:min], max: d[:max], interval: 1,
                                        default: d[:default], description: d[:description], category: d[:category] })
      end
    end
  end
end
