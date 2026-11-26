cask "flmeow" do
  version "VERSION"

  on_macos do
    arch arm: "arm64", intel: "amd64"

    sha256 arm:   "ARM_SHA256",
           intel: "AMD_SHA256"

    url "https://github.com/Alumos/FlMeow/releases/download/v#{version}/FlMeow-#{version}-macos-#{arch}.dmg"
  end

  name "FlMeow"
  desc "Multi-platform proxy client based on meowx-core"
  homepage "https://github.com/Alumos/FlMeow"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on :macos

  app "FlMeow.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-rd", "com.apple.quarantine", "{{appdir}}/FlMeow.app"],
        writable_paths: ["FlMeow.app"],
        writable_base:  :appdir
  end

  uninstall quit: "com.alumos.flmeow"

  zap trash: [
    "~/Library/Application Support/com.alumos.flmeow",
    "~/Library/Caches/com.alumos.flmeow",
    "~/Library/Preferences/com.alumos.flmeow.plist",
    "~/Library/Saved Application State/com.alumos.flmeow.savedState",
  ]
end
