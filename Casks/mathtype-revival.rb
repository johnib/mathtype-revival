# MathType Revival: Homebrew cask (tap: johnib/homebrew-tap, see docs/install.md).
# scripts/cask.sh <tag> rewrites version, sha256 and asset_id from the GitHub release.
cask "mathtype-revival" do
  version "0.1.0"
  sha256 "9763d9c852e9bdf53877d391e383b9c334ea89657124ccb98f3247d286561cba"

  # The repository is private: the zip comes from the GitHub API asset endpoint, which
  # needs a token. HOMEBREW_GITHUB_API_TOKEN if set, else the GitHub CLI login (gh).
  asset_id = "916295596"
  token = ENV.fetch("HOMEBREW_GITHUB_API_TOKEN", nil).presence || GitHub::API.credentials
  headers = ["Accept: application/octet-stream"]
  headers << "Authorization: Bearer #{token}" if token.present?
  url "https://api.github.com/repos/johnib/mathtype-revival/releases/assets/#{asset_id}",
      header: headers
  name "MathType Revival"
  desc "Equation editor for Pages, opened with Cmd+E"
  homepage "https://github.com/johnib/mathtype-revival"

  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "MathTypeRevival.app"
  binary "#{appdir}/MathTypeRevival.app/Contents/MacOS/mtr"
  manpage "#{appdir}/MathTypeRevival.app/Contents/Resources/mtr.1"
  bash_completion "#{appdir}/MathTypeRevival.app/Contents/Resources/mtr.bash"
  zsh_completion "#{appdir}/MathTypeRevival.app/Contents/Resources/_mtr"

  uninstall quit: "com.example.mathtyperevival"

  zap trash: [
    "~/Library/Application Support/com.example.mathtyperevival",
    "~/Library/Caches/com.example.mathtyperevival",
    "~/Library/HTTPStorages/com.example.mathtyperevival",
    "~/Library/Logs/MathType Revival",
    "~/Library/Preferences/com.example.mathtyperevival.plist",
    "~/Library/Saved Application State/com.example.mathtyperevival.savedState",
  ]

  caveats <<~EOS
    MathType Revival is signed with a local certificate, not notarized by Apple.
    On first open macOS blocks it: open System Settings > Privacy & Security and
    click "Open Anyway" next to MathType Revival (once; brew upgrade keeps the
    approval while new versions are signed with the same certificate).

    Then allow it once in System Settings > Privacy & Security > Accessibility,
    so Cmd+E works in Pages. Details: #{homepage}/blob/main/docs/install.md

    The mtr command line tool is linked into the PATH. While the build is not notarized,
    macOS can stop its first run ("killed"): allow it under Privacy & Security too.

    The app sends no usage data or crash reports unless you turn telemetry on.
    Details: #{homepage}/blob/main/PRIVACY.md
  EOS
end
