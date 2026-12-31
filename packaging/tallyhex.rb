# The Homebrew formula. It lives here and is copied to the homebrew-tap repo for each release.
class Tallyhex < Formula
  desc "Menu bar app that shows what Claude Code usage is worth, and why"
  homepage "https://github.com/reallydeep/Tallyhex"
  url "https://github.com/reallydeep/Tallyhex/archive/refs/tags/v2.0.0.tar.gz"
  sha256 "SET_BY_RELEASE"
  license "MIT"

  depends_on macos: :sonoma

  def install
    system "scripts/build-app.sh", buildpath/"out", "--disable-sandbox"
    prefix.install "out/Tallyhex.app"
  end

  def caveats
    <<~EOS
      Start Tallyhex, then look for the hexagon in the menu bar:
        open #{opt_prefix}/Tallyhex.app

      To see it in Applications:
        ln -sf #{opt_prefix}/Tallyhex.app /Applications/Tallyhex.app
    EOS
  end

  test do
    assert_match version.to_s, shell_output("plutil -p #{prefix}/Tallyhex.app/Contents/Info.plist")
  end
end
