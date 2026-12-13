class DriveSpeed < Formula
  desc "Measure sequential drive read and write speeds on macOS"
  homepage "https://github.com/guerrerocarlos/drive-speed"
  url "https://github.com/guerrerocarlos/drive-speed/releases/download/v1.1.6/DriveSpeed-1.1.6-macos-arm64.tar.gz"
  version "1.1.6"
  sha256 "0d221d496a1e0b65b6bc017e88131648500a12634d4ea884b379a1cbc50fcc95"
  # Make the stable package supersede installations of the old HEAD-only formula.
  version_scheme 1

  depends_on arch: :arm64
  depends_on macos: :sonoma

  def install
    # Homebrew may enter the only directory in the archive when staging it.
    contents = (buildpath/"Contents").directory? ? buildpath/"Contents" : buildpath/"Drive Speed.app/Contents"
    (prefix/"Drive Speed.app").install contents
    (bin/"drive-speed").write <<~SH
      #!/bin/bash
      exec /usr/bin/open "#{opt_prefix}/Drive Speed.app" "$@"
    SH
  end

  def caveats
    <<~EOS
      Run drive-speed to launch the app.
      To add the Applications icon, install the companion cask once:
        brew install --cask guerrerocarlos/drive-speed/drive-speed-app
      Quit Drive Speed before updating with brew upgrade #{full_name}.
    EOS
  end

  test do
    app = prefix/"Drive Speed.app"
    assert_predicate bin/"drive-speed", :executable?
    assert_predicate app/"Contents/MacOS/DriveSpeed", :executable?
    assert_equal version.to_s, shell_output("/usr/bin/plutil -extract CFBundleShortVersionString raw '#{app}/Contents/Info.plist'").strip
    system "/usr/bin/codesign", "--verify", "--deep", "--strict", app
  end
end
