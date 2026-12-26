# frozen_string_literal: true

# MathType Revival: Homebrew cask (tap: johnib/homebrew-tap, see docs/install.md).
# scripts/cask.sh <tag> [zip] sets version and sha256. The release workflow runs it and pushes
# the result to the tap (docs/releasing.md).
cask "mathtype-revival" do
  version "0.3.6"
  sha256 "1726c7a2480037c5dcb04acbdc4b4c1ba4469f6c2b9020fa669a57bbe0a8e30a"

  url "https://github.com/johnib/mathtype-revival/releases/download/v#{version}/MathTypeRevival-#{version}.zip"
  name "MathType Revival"
  desc "Equation editor for Pages, opened with Cmd+E"
  homepage "https://github.com/johnib/mathtype-revival"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "MathTypeRevival.app"
  binary "#{appdir}/MathTypeRevival.app/Contents/MacOS/mtr"
  manpage "#{appdir}/MathTypeRevival.app/Contents/Resources/mtr.1"
  bash_completion "#{appdir}/MathTypeRevival.app/Contents/Resources/mtr.bash"
  zsh_completion "#{appdir}/MathTypeRevival.app/Contents/Resources/_mtr"

  uninstall quit: "dev.barazany.mathtyperevival"

  zap trash: [
    "~/Library/Application Support/com.example.mathtyperevival",
    "~/Library/Application Support/dev.barazany.mathtyperevival",
    "~/Library/Caches/dev.barazany.mathtyperevival",
    "~/Library/HTTPStorages/dev.barazany.mathtyperevival",
    "~/Library/Logs/MathType Revival",
    "~/Library/Preferences/com.example.mathtyperevival.plist",
    "~/Library/Preferences/dev.barazany.mathtyperevival.plist",
    "~/Library/Saved Application State/dev.barazany.mathtyperevival.savedState",
  ]

  caveats <<~EOS
    If macOS blocks the first open ("Apple could not verify ..."), open System Settings >
    Privacy & Security and click "Open Anyway" next to MathType Revival. A release that is
    not notarized needs this once; brew upgrade keeps the approval while new versions are
    signed with the same certificate.

    Then allow it once in System Settings > Privacy & Security > Accessibility,
    so Cmd+E works in Pages. Details: #{homepage}/blob/main/docs/install.md

    The mtr command line tool is linked into the PATH. If macOS stops its first run
    ("killed"), allow it under Privacy & Security too.

    The app sends anonymous usage, error and crash reports. To turn this off, open
    Privacy... in the menu of its menu bar icon.
    Details: #{homepage}/blob/main/PRIVACY.md

    The code is source-available under the MITNC-1.0 license.
    Details: #{homepage}/blob/main/LICENSE

    MathType is a trademark of WIRIS. This project is not connected with, or endorsed by,
    WIRIS or Design Science. It uses no code, fonts or artwork from MathType.
  EOS
end
