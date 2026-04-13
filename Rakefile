require "rake"
require "erb"

HRM_DIR   = "config/hrm"
TEMPLATES = FileList["#{HRM_DIR}/*.dtsi.erb"]
GENERATED = TEMPLATES.ext("")

task default: :dtsi
task dtsi: GENERATED

rule ".dtsi" => ".dtsi.erb" do |t|
  puts "erb #{t.source} → #{t.name}"
  File.write(t.name, ERB.new(File.read(t.source), trim_mode: "-").result)
end

task :clean do
  GENERATED.each { |f| File.delete(f) if File.exist?(f) }
end
