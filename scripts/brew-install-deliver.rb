# frozen_string_literal: true
# Copyright 2026 Contextual, Inc. https://agentrq.com
# This notice may not be modified or removed.

# 先在项目根目录执行 pnpm run build；安装阶段只复制 backend 构建产物。
# 在项目根目录登记本地 tap 和来源（tap-new 仅首次需要）：
#   brew tap-new local/backstage
#   mkdir -p "$(brew --repository)/Library/Taps/local/homebrew-backstage/Sources"
#   ln -sfn "$(pwd -P)/scripts/brew-install-deliver.rb" "$(brew --repository)/Library/Taps/local/homebrew-backstage/Formula/brew-install-deliver.rb"
#   ln -sfn "$(pwd -P)" "$(brew --repository)/Library/Taps/local/homebrew-backstage/Sources/brew-install-deliver"
#
# Formula 软链接与目标文件同名，统一使用 brew-install-deliver；类名为 BrewInstallDeliver。
#
# 安装：
#   brew install local/backstage/brew-install-deliver
# 启动 / 停止：
#   brew services start local/backstage/brew-install-deliver
#   brew services stop local/backstage/brew-install-deliver
# 更新：重新构建，停止服务，brew uninstall local/backstage/brew-install-deliver，
# 再执行上面的安装和启动命令。程序删除后，var/brew-install-deliver 中的数据仍保留。

require "download_strategy"
require "fileutils"
require "tmpdir"
require "uri"

class BrewInstallDeliverLocalDownloadStrategy < AbstractDownloadStrategy
  def cached_location
    @cached_location ||= cache/"brew-install-deliver--local-binary"
  end

  def fetch(timeout: nil)
    source = Pathname(URI::DEFAULT_PARSER.unescape(URI.parse(url).path))
    unless source.file? && source.executable?
      raise "缺少可执行的 backend 构建产物：#{source}。请确认 Sources/brew-install-deliver 指向项目目录，并先在项目根目录运行 pnpm run build。"
    end

    cache.mkpath
    staging = Pathname(Dir.mktmpdir("brew-install-deliver-", cache))
    begin
      # 每次获取都复制当前产物，固定版本号也不会复用上一次构建。
      FileUtils.copy_file(source, staging/"agentrq", true)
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

class BrewInstallDeliver < Formula
  desc "Local AgentRQ backend with an embedded web app"
  homepage "https://github.com/agentrq/agentrq"
  # 仅满足 Homebrew 的格式要求；更新使用卸载后重装，不维护版本。
  version "0"
  source_path = HOMEBREW_REPOSITORY/"Library/Taps/local/homebrew-backstage/Sources/brew-install-deliver/backend/cmd/server/agentrq_binary"
  source_url_path = URI::DEFAULT_PARSER.escape(source_path.to_s, %r{[^A-Za-z0-9/._~-]})
  url "file://#{source_url_path}", using: BrewInstallDeliverLocalDownloadStrategy
  license "AGPL-3.0-only"

  def data_dir
    var/"brew-install-deliver"
  end

  def install
    bin.install "agentrq"
    (bin/"agentrq").chmod 0755
  end

  def post_install
    # 只补建目录，不初始化、覆盖或删除已有数据。它们不属于程序的 prefix。
    (data_dir/"storage").mkpath
    (data_dir/"logs").mkpath
  end

  service do
    run [bin/"agentrq"]
    environment_variables ENV: "production",
                          AGENTRQ_SQLITE_DSN: var/"brew-install-deliver/agentrq.db",
                          AGENTRQ_STORAGE_DIR: var/"brew-install-deliver/storage"
    keep_alive true
    log_path var/"brew-install-deliver/logs/stdout.log"
    error_log_path var/"brew-install-deliver/logs/stderr.log"
  end

  def caveats
    <<~EOS
      程序：#{bin}/agentrq
      数据库：#{data_dir}/agentrq.db
      文件存储与持久队列：#{data_dir}/storage
      日志：#{data_dir}/logs

      启动：brew services start local/backstage/brew-install-deliver
      停止：brew services stop local/backstage/brew-install-deliver
      访问：http://127.0.0.1:22077

      更新：先在项目根目录运行 pnpm run build，然后执行：
        brew services stop local/backstage/brew-install-deliver
        brew uninstall local/backstage/brew-install-deliver
        brew install local/backstage/brew-install-deliver
        brew services start local/backstage/brew-install-deliver

      卸载和重装均保留 #{data_dir}，不会清除数据库、文件或持久队列。
    EOS
  end
end
