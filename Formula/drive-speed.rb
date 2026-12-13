class DriveSpeed < Formula
  desc "Measure sequential drive read and write speeds on macOS"
  homepage "https://github.com/guerrerocarlos/drive-speed"
  head "https://github.com/guerrerocarlos/drive-speed.git", branch: "main"

  depends_on macos: :sonoma

  def install
    system "/bin/bash", "build.sh", *std_swift_args
    prefix.install "dist/Drive Speed.app"
    (bin/"drive-speed").write <<~SH
      #!/bin/bash
      exec /usr/bin/open "#{opt_prefix}/Drive Speed.app" "$@"
    SH
  end

  def post_install
    # Sign after Homebrew has finished processing the executable.
    system "/usr/bin/codesign", "--force", "--sign", "-", prefix/"Drive Speed.app"
  end

  def caveats
    <<~EOS
      Run drive-speed to launch the app.
      You can also open "#{opt_prefix}/Drive Speed.app" in Finder.
      Quit Drive Speed before updating with brew upgrade --fetch-HEAD #{full_name}.
    EOS
  end

  test do
    app = prefix/"Drive Speed.app"
    assert_predicate bin/"drive-speed", :executable?
    assert_predicate app/"Contents/MacOS/DriveSpeed", :executable?
    system "/usr/bin/codesign", "--verify", "--deep", "--strict", app
  end
end
