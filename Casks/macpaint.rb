cask "macpaint" do
  version "1.2.2"
  sha256 "2465bdd3fdd41413b448a2e757042ce9545f2d3c535051f2a17538d9f6a6e5b2"

  url "https://github.com/fbwest/MacPaint/releases/download/v#{version}/MacPaint-Apple-Silicon.zip"
  name "MacPaint"
  desc "Native raster image editor with layers and a Paint-style interface"
  homepage "https://github.com/fbwest/MacPaint"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "MacPaint.app"
end
