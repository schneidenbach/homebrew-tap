require_relative "../lib/custom_download_strategy"

class Skyframe < Formula
  desc "Componentized macOS desktop AI agent with native Swift overlay and Blackwell/Metal VLM backends"
  homepage "https://github.com/schneidenbach/skyframe"
  url "https://github.com/schneidenbach/skyframe/releases/download/v0.2.18/Skyframe-macos-arm64.tar.gz", using: GitHubPrivateRepositoryReleaseDownloadStrategy
  version "0.2.18"
  sha256 "aab251a96bb0220594dc3ea442e13c33376a28465465bf4b6c2d0f2550bee60f"

  depends_on macos: :sonoma
  depends_on arch: :arm64
  depends_on "python@3.12"

  def install
    system "ditto", "bin/Skyframe.app", "#{prefix}/Skyframe.app"
    (libexec/"bin").mkpath
    system "ditto", "bin/SkyframeProbe", "#{libexec}/bin/SkyframeProbe"
    chmod 0755, libexec/"bin/SkyframeProbe"

    (libexec/"configs").install Dir["configs/*.yaml"]
    # Keep wheelhouse as .whl zips in Cellar so Homebrew's fix_dynamic_linkage
    # never rewrites unpacked Python wheel dylibs (e.g. av/.dylibs/libopus.0.dylib HeaderPadError).
    (libexec/"wheelhouse").install Dir["wheelhouse/*.whl"]

    (bin/"skyframe").write <<~SH
      #!/usr/bin/env bash
      set -euo pipefail
      SKYFRAME_HOME="${HOME}/.skyframe"
      if [[ ! -f "${SKYFRAME_HOME}/pipeline.yaml" ]]; then
        mkdir -p "${SKYFRAME_HOME}/configs"
        cp -n "#{opt_libexec}/configs/"*.yaml "${SKYFRAME_HOME}/configs/" || true
        cp "#{opt_libexec}/configs/pipeline.blackwell-flagship.yaml" "${SKYFRAME_HOME}/pipeline.yaml"
      fi
      VENV_DIR="#{var}/skyframe/venv"
      MARKER="${VENV_DIR}/.skyframe-formula-version"
      if [[ ! -x "${VENV_DIR}/bin/skyframe" || "$(cat "${MARKER}" 2>/dev/null || true)" != "#{version}" ]]; then
        mkdir -p "$(dirname "${VENV_DIR}")"
        rm -rf "${VENV_DIR}"
        "#{Formula["python@3.12"].opt_bin}/python3.12" -m venv "${VENV_DIR}"
        WHEEL="$(ls -1 "#{opt_libexec}/wheelhouse"/skyframe-*.whl | head -n 1)"
        "${VENV_DIR}/bin/pip" install --no-index --no-build-isolation --find-links "#{opt_libexec}/wheelhouse" --force-reinstall "${WHEEL}"
        printf '%s\n' "#{version}" > "${MARKER}"
      fi
      export SKYFRAME_CONFIG="${SKYFRAME_CONFIG:-${SKYFRAME_HOME}/pipeline.yaml}"
      export SKYFRAME_OVERLAY_BIN="${SKYFRAME_OVERLAY_BIN:-#{opt_prefix}/Skyframe.app}"
      export SKYFRAME_PROBE_BIN="${SKYFRAME_PROBE_BIN:-#{opt_libexec}/bin/SkyframeProbe}"
      exec "${VENV_DIR}/bin/skyframe" "$@"
    SH
    chmod 0755, bin/"skyframe"
  end

  def post_install
    # Install Python wheels into var/skyframe/venv AFTER Cellar relocation/linkage checks.
    venv = var/"skyframe/venv"
    venv.parent.mkpath
    rm_rf venv
    system Formula["python@3.12"].opt_bin/"python3.12", "-m", "venv", venv
    wheel = Dir[libexec/"wheelhouse/skyframe-*.whl"].first
    odie "skyframe wheel not found in libexec/wheelhouse/" unless wheel
    system venv/"bin/pip", "install", "--no-index", "--no-build-isolation",
           "--find-links", libexec/"wheelhouse", "--force-reinstall", wheel
    (venv/".skyframe-formula-version").write("#{version}\n")
  end

  def caveats
    <<~EOS
      `schneidenbach/skyframe` is a private repo; Homebrew authenticates via
      `gh auth login` or `HOMEBREW_GITHUB_API_TOKEN`.

      Zero-Terminal-TCC permissions (one-time):
        Grant Screen Recording and Accessibility ONLY to:
          #{opt_prefix}/Skyframe.app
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
    system "codesign", "--verify", "--deep", "--strict", "#{prefix}/Skyframe.app"
    system "codesign", "--verify", "--strict", "#{libexec}/bin/SkyframeProbe"
  end
end
