# Homebrew cask for Stagehand. scripts/release.sh fills in @VERSION@, @SHA256@ and @REPO@
# and writes the result to the tap repository (Casks/stagehand.rb).
cask "stagehand" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/@REPO@/releases/download/v#{version}/Stagehand-#{version}.zip"
  name "Stagehand"
  desc "Builds Ableton Live performance sets from stem folders"
  homepage "https://github.com/@REPO@"

  depends_on macos: ">= :ventura"

  app "Stagehand.app"

  # The app has no Developer ID signature, so Gatekeeper would block every new download.
  # Removing the quarantine mark after install lets it open, on first install and after each upgrade.
  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Stagehand.app"]
  end

  zap trash: "~/Library/Application Support/LiveSetBuilder"
end
