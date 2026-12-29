# frozen_string_literal: true

# 首次安装（在项目根目录执行）：
#   brew tap-new local/backstage
#   mkdir -p "$(brew --repository)/Library/Taps/local/homebrew-backstage/Sources"
#   ln -sfn "$(pwd -P)/scripts/brew-install-agentrqd.rb" "$(brew --repository)/Library/Taps/local/homebrew-backstage/Formula/brew-install-agentrqd.rb"
#   ln -sfn "$(pwd -P)" "$(brew --repository)/Library/Taps/local/homebrew-backstage/Sources/brew-install-agentrqd"
#   pnpm run build
#   brew install local/backstage/brew-install-agentrqd
#   brew services start local/backstage/brew-install-agentrqd
#
# 升级重装（在项目根目录执行）：
#   pnpm run build
#   brew services stop local/backstage/brew-install-agentrqd
#   brew reinstall local/backstage/brew-install-agentrqd
#   brew services start local/backstage/brew-install-agentrqd
#
# 程序：$(brew --prefix)/opt/brew-install-agentrqd/bin/agentrqd
# Profile：production
# 配置与凭据：~/Library/Application Support/agentrqd/
# 日志：$(brew --prefix)/var/brew-install-agentrqd/logs
#
# 重装或卸载均保留配置、凭据和日志。

require "download_strategy"
require "fileutils"
require "tmpdir"
require "uri"

class BrewInstallAgentrqdLocalDownloadStrategy < AbstractDownloadStrategy
  def cached_location
    @cached_location ||= cache/"brew-install-agentrqd--local-binary"
  end

  def fetch(timeout: nil)
    source = Pathname(URI::DEFAULT_PARSER.unescape(URI.parse(url).path))
    unless source.file? && source.executable?
      raise "缺少可执行的 agentrqd 构建产物：#{source}。请确认 Sources/brew-install-agentrqd 指向项目目录，并先在项目根目录运行 pnpm run build。"
    end

    cache.mkpath
    staging = Pathname(Dir.mktmpdir("brew-install-agentrqd-", cache))
    begin
      # 每次获取都复制当前产物，固定版本号也不会复用上一次构建。
      FileUtils.copy_file(source, staging/"agentrqd", true)
      FileUtils.rm_rf(cached_location)
      FileUtils.mv(staging, cached_location)
    ensure
      FileUtils.rm_rf(staging) if staging.exist?
    end
  end

  def stage(&block)
    # 缓存是目录，其中只有已构建的二进制，不执行编译或解压二进制。
    UnpackStrategy::Directory.new(cached_location).extract(
      to: Pathname.pwd, verbose: verbose? && !quiet?
    )
    chdir(&block) if block
  end
end

class BrewInstallAgentrqd < Formula
  desc "Local AgentRQ machine daemon for the production profile"
  homepage "https://github.com/agentrq/agentrq"
  # 仅满足 Homebrew 的格式要求；更新使用卸载后重装，不维护版本。
  version "0"
  source_path = HOMEBREW_REPOSITORY/"Library/Taps/local/homebrew-backstage/Sources/brew-install-agentrqd/daemon/agentrqd_binary"
  source_url_path = URI::DEFAULT_PARSER.escape(source_path.to_s, %r{[^A-Za-z0-9/._~-]})
  url "file://#{source_url_path}", using: BrewInstallAgentrqdLocalDownloadStrategy
  license "Apache-2.0"

  def data_dir
    var/"brew-install-agentrqd"
  end

  def install
    bin.install "agentrqd"
    (bin/"agentrqd").chmod 0755
  end

  def post_install
    (data_dir/"logs").mkpath
  end

  service do
    run [bin/"agentrqd", "serve", "--foreground", "--profile", "production"]
    # 正常退出保持停止；异常退出及面板重启的退出码 75 由 service 重新拉起。
    keep_alive successful_exit: false
    throttle_interval 10
    stop_timeout 30
    log_path var/"brew-install-agentrqd/logs/stdout.log"
    error_log_path var/"brew-install-agentrqd/logs/stderr.log"
  end

  def caveats
    <<~EOS
      Agentrqd 安装成功。
    EOS
  end
end
