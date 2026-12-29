require_relative "../lib/custom_download_strategy"

class Skyframe < Formula
  desc "Componentized macOS desktop AI agent with native Swift overlay and Blackwell/Metal VLM backends"
  homepage "https://github.com/schneidenbach/skyframe"
  url "https://github.com/schneidenbach/skyframe/releases/download/v0.2.1/Skyframe-macos-arm64.tar.gz", using: GitHubPrivateRepositoryReleaseDownloadStrategy
  version "0.2.1"
  sha256 "51844dd571c8cedcbd0c4774e617af07e013c02a6b5eccc57c4a0f84272bca58"

  depends_on macos: :sonoma
  depends_on arch: :arm64
  depends_on "python@3.12"

  def install
    system "ditto", "bin/SkyframeOverlay.app", "#{prefix}/SkyframeOverlay.app"
    (libexec/"bin").mkpath
    system "ditto", "bin/SkyframeProbe", "#{libexec}/bin/SkyframeProbe"
    chmod 0755, libexec/"bin/SkyframeProbe"

    (libexec/"configs").install Dir["configs/*.yaml"]

    venv = libexec/"venv"
    system Formula["python@3.12"].opt_bin/"python3.12", "-m", "venv", venv
    wheel = Dir[buildpath/"wheelhouse/skyframe-*.whl"].first
    odie "skyframe wheel not found in wheelhouse/" unless wheel
    system venv/"bin/pip", "install", "--no-index", "--no-build-isolation",
           "--find-links", buildpath/"wheelhouse", wheel

    (bin/"skyframe").write <<~SH
      #!/usr/bin/env bash
      set -euo pipefail
      SKYFRAME_HOME="${HOME}/.skyframe"
      if [[ ! -f "${SKYFRAME_HOME}/pipeline.yaml" ]]; then
        mkdir -p "${SKYFRAME_HOME}/configs"
        cp -n "#{opt_libexec}/configs/"*.yaml "${SKYFRAME_HOME}/configs/" || true
        cp "#{opt_libexec}/configs/pipeline.blackwell-flagship.yaml" "${SKYFRAME_HOME}/pipeline.yaml"
      fi
      export SKYFRAME_CONFIG="${SKYFRAME_CONFIG:-${SKYFRAME_HOME}/pipeline.yaml}"
      export SKYFRAME_OVERLAY_BIN="${SKYFRAME_OVERLAY_BIN:-#{opt_prefix}/SkyframeOverlay.app}"
      export SKYFRAME_PROBE_BIN="${SKYFRAME_PROBE_BIN:-#{opt_libexec}/bin/SkyframeProbe}"
      exec "#{opt_libexec}/venv/bin/skyframe" "$@"
    SH
    chmod 0755, bin/"skyframe"
  end

  def caveats
    <<~EOS
      `schneidenbach/skyframe` is a private repo; Homebrew authenticates via
      `gh auth login` or `HOMEBREW_GITHUB_API_TOKEN`.

      Zero-Terminal-TCC permissions (one-time):
        Grant Screen Recording and Accessibility ONLY to:
          #{opt_prefix}/SkyframeOverlay.app
        (Never grant them to Terminal / iTerm / VS Code.)

      Quick start:
        skyframe dev
        # In a second terminal:
        skyframe doctor
        skyframe run --text "Open Calculator and compute 47 times 19"
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/skyframe --version")
    system "codesign", "--verify", "--deep", "--strict", "#{prefix}/SkyframeOverlay.app"
    system "codesign", "--verify", "--strict", "#{libexec}/bin/SkyframeProbe"
  end
end
