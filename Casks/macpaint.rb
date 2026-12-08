cask "macpaint" do
  version "1.2.3"
  sha256 "a2afa7984a615765f351989055531fae6065330295fba349c27d6e8a88237810"

  url "https://github.com/fbwest/MacPaint/releases/download/v#{version}/MacPaint-Apple-Silicon.zip"
  name "MacPaint"
  desc "Native raster image editor with layers and a Paint-style interface"
  homepage "https://github.com/fbwest/MacPaint"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "MacPaint.app"
end
