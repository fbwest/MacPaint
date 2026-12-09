cask "macpaint" do
  version "1.3"
  sha256 "8c21afd8c360547bce0ade76311ee6b96386f591de5843e9c7cc1873617df256"

  url "https://github.com/fbwest/MacPaint/releases/download/v#{version}/MacPaint-Apple-Silicon.zip"
  name "MacPaint"
  desc "Native raster image editor with layers and a Paint-style interface"
  homepage "https://github.com/fbwest/MacPaint"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "MacPaint.app"
end
