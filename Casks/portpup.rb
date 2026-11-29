cask "portpup" do
  version "1.2.0"
  sha256 "9c3d395f1ed7b8fa233f88cc54866dd68c836677fe1011d36ac12c5d11ad75be"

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
