require "download_strategy"
require "json"
require "net/http"
require "uri"

# Downloads release assets from a private GitHub repository using
# HOMEBREW_GITHUB_API_TOKEN or `gh auth token`, resolving the 302 pre-signed
# URL in Ruby so the Bearer token is never passed on curl's CLI or forwarded to S3.
class GitHubPrivateRepositoryReleaseDownloadStrategy < CurlDownloadStrategy
  GITHUB_RELEASE_URL_RE = %r{^https://github\.com/([^/]+)/([^/]+)/releases/download/([^/]+)/([^/]+)$}

  def initialize(url, name, version, **meta)
    super
    parse_url_pattern
  end

  def parse_url_pattern
    match = url.match(GITHUB_RELEASE_URL_RE)
    raise CurlDownloadStrategyError, "Invalid GitHub release URL: #{url}" unless match

    @owner, @repo, @tag, @filename = match.captures
  end

  def _fetch(url:, resolved_url:, timeout:)
    token = resolve_github_token
    asset_id = resolve_asset_id(token)
    presigned_url = resolve_presigned_asset_url(asset_id, token)
    curl_download presigned_url, to: temporary_path, timeout: timeout
  end

  private

  def resolve_github_token
    token = ENV["HOMEBREW_GITHUB_API_TOKEN"].to_s.strip
    return token unless token.empty?

    %w[/opt/homebrew/bin/gh /usr/local/bin/gh gh].each do |gh_bin|
      next if gh_bin.start_with?("/") && !File.executable?(gh_bin)

      out = IO.popen([gh_bin, "auth", "token"], err: File::NULL, &:read).to_s.strip
      return out if $?.success? && !out.empty?
    rescue Errno::ENOENT
      next
    end

    raise CurlDownloadStrategyError,
          "Authentication required for private repo #{@owner}/#{@repo}. " \
          "Run `gh auth login` or set HOMEBREW_GITHUB_API_TOKEN."
  end

  def api_get(uri_str, token, accept:)
    uri = URI(uri_str)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") do |http|
      req = Net::HTTP::Get.new(uri)
      req["Authorization"] = "Bearer #{token}"
      req["Accept"] = accept
      req["User-Agent"] = "Homebrew-schneidenbach-tap"
      req["X-GitHub-Api-Version"] = "2022-11-28"
      http.request(req)
    end
  end

  def resolve_asset_id(token)
    release_uri = "https://api.github.com/repos/#{@owner}/#{@repo}/releases/tags/#{@tag}"
    res = api_get(release_uri, token, accept: "application/vnd.github+json")
    unless res.is_a?(Net::HTTPSuccess)
      raise CurlDownloadStrategyError,
            "GitHub API returned #{res.code} for #{@owner}/#{@repo} tag #{@tag}. " \
            "Check repository access for your gh / HOMEBREW_GITHUB_API_TOKEN credentials."
    end

    data = JSON.parse(res.body)
    asset = Array(data["assets"]).find { |a| a["name"] == @filename }
    unless asset && asset["id"]
      raise CurlDownloadStrategyError,
            "Asset #{@filename} not found in release #{@tag} of #{@owner}/#{@repo}."
    end

    asset["id"]
  end

  def resolve_presigned_asset_url(asset_id, token)
    asset_uri = "https://api.github.com/repos/#{@owner}/#{@repo}/releases/assets/#{asset_id}"
    res = api_get(asset_uri, token, accept: "application/octet-stream")
    unless res.is_a?(Net::HTTPRedirection) && res["location"]
      raise CurlDownloadStrategyError,
            "Expected redirect for asset #{@filename} (id=#{asset_id}), got HTTP #{res.code}."
    end

    res["location"]
  end
end
