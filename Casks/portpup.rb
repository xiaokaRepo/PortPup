cask "portpup" do
  version "1.1.0"
  sha256 "b4877f48307c59c6f045b07e0c9e4af2daf1657d071a288eee1262414687b0ed"

  url "https://github.com/xiaokaRepo/PortPup/releases/download/v#{version}/PortPup-v#{version}-macos-universal.zip"
  name "看门狗 (PortPup)"
  desc "Ultra-lightweight native macOS menu bar port manager"
  homepage "https://github.com/xiaokaRepo/PortPup"

  depends_on macos: ">= :ventura"

  app "PortPup.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-cr", "#{appdir}/PortPup.app"]
  end

  zap trash: [
    "~/Library/Preferences/com.portpup.app.plist",
    "~/Library/LaunchAgents/com.portpup.app.plist"
  ]
end
