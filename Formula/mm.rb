# frozen_string_literal: true

# Homebrew tap of this repository (not homebrew/core — the name `mm` is too short
# for core until a tagged release and a stable install base exist).
#
#   brew tap r0pr1/mm https://github.com/R0PR1/a-little-Mac-Maintenance-Tool
#   brew install r0pr1/mm/mm
#
# For each release, tag main first, then update url and sha256 here and in
# packaging/homebrew/mm.rb. See docs/homebrew.md.

class Mm < Formula
  desc "Tiny macOS health dashboard and safe Homebrew maintenance CLI"
  homepage "https://github.com/R0PR1/a-little-Mac-Maintenance-Tool"
  url "https://github.com/R0PR1/a-little-Mac-Maintenance-Tool/archive/refs/tags/v0.3.0.tar.gz"
  sha256 "59a2364fdd64b04ceefe3f8c9ccd1603e8db69c70bf438421ae793ebb6a99dd2"
  license "MIT"
  head "https://github.com/R0PR1/a-little-Mac-Maintenance-Tool.git", branch: "main"

  depends_on :macos

  def install
    libexec.install "bin", "lib", "launchd", "completions", "macos", "scripts", "docs", "skills", "VERSION"
    (bin/"mm").write <<~EOS
      #!/bin/bash
      exec "#{libexec}/bin/mm" "$@"
    EOS
    chmod 0755, bin/"mm"
    zsh_completion.install libexec/"completions/_mm"
  end

  def caveats
    <<~EOS
      mm never upgrades packages unless you run `mm upgrade`
      or enable weekly_upgrade in ~/.config/mm/config.

      After install:
        mm schedule enable daily
        mm menubar enable

      Rebuild the menu extra after `brew upgrade mm`:
        mm menubar disable && mm menubar enable
    EOS
  end

  test do
    assert_match(/^mm /, shell_output("#{bin}/mm version"))
  end
end
