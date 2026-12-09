cask "portpup" do
  version "1.3.0"
  sha256 "7690018a84d7b9ff44bc69d829ddab6ecb18ad28e79c70f939a1b58ea9ead5f8"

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
