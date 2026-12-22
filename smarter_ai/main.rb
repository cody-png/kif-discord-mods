#===============================================================================
# Smarter AI - entry point
#   Loads scripts/*.rb in a fixed order, then the KIF: Elite Redux support if
#   that mod is on. Runs once, whether KIF or the Mod Manager loads it.
#===============================================================================
return if defined?(::SmartAI::LOADED)

module SmartAI
  LOADED      = true
  LOAD_ERRORS = []     # scripts that failed to load
  ROOT        = File.dirname(File.expand_path(__FILE__))
  # version from mod.json, so there is one place to change it
  VERSION     = (File.read(File.join(ROOT, "mod.json"))[/"version"\s*:\s*"([^"]+)"/, 1] rescue nil) || "?"
end

# One broken file is logged and skipped; the rest of the mod still loads.
# 040_KIFER.rb is not in this list: SmartAI.load_compat loads it only when
# KIF: Elite Redux is on.
["001_Core", "010_Damage", "020_Status", "030_Switching", "090_Hooks"].each do |name|
  begin
    load File.join(SmartAI::ROOT, "scripts", "#{name}.rb")
  rescue ScriptError, StandardError => e
    SmartAI::LOAD_ERRORS << "#{name}.rb: #{e.class}: #{e.message.lines.first.to_s.strip}"
    SmartAI.sys_log("#{name}.rb not loaded: #{e.class}: #{e.message.lines.first.to_s.strip}") if SmartAI.respond_to?(:sys_log)
  end
end

SmartAI.load_compat if SmartAI.respond_to?(:load_compat)
SmartAI.sys_log("Smarter AI #{SmartAI::VERSION} loaded") if SmartAI.respond_to?(:sys_log)
