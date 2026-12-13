class DriveSpeed < Formula
  desc "Measure sequential drive read and write speeds on macOS"
  homepage "https://github.com/guerrerocarlos/drive-speed"
  url "https://github.com/guerrerocarlos/drive-speed/releases/download/v1.1.0/DriveSpeed-1.1.0-macos-arm64.tar.gz"
  version "1.1.0"
  sha256 "ad46a9104f0f345e5458982884e4c438288c5afb65517adb456690545de459a2"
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
      You can also open "#{opt_prefix}/Drive Speed.app" in Finder.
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
