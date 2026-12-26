# Waits (bounded) until Postgres and Redis accept connections.
# Railway starts all services together, and the pre-deploy command is not
# retried: without this wait a database that comes up later than the web image
# fails the whole first deployment. db:chatwoot_prepare cannot simply be re-run
# either, because it skips the seed once the schema exists.
require 'pg'
require 'socket'
require 'uri'

$stdout.sync = true

LIMIT_SECONDS = Integer(ENV.fetch('SERVICE_WAIT_SECONDS', '600'))
DEADLINE = Process.clock_gettime(Process::CLOCK_MONOTONIC) + LIMIT_SECONDS

def postgres_ready?
  url = ENV['DATABASE_URL'].to_s
  return PG::Connection.ping(url) == PG::PQPING_OK unless url.empty?

  # ping answers OK for a running server even if the database does not exist yet
  PG::Connection.ping(
    host: ENV.fetch('POSTGRES_HOST', 'localhost'),
    port: ENV.fetch('POSTGRES_PORT', '5432'),
    user: ENV.fetch('POSTGRES_USERNAME', 'postgres'),
    dbname: 'postgres',
    connect_timeout: 5
  ) == PG::PQPING_OK
end

def redis_ready?
  uri = URI.parse(ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'))
  Socket.tcp(uri.host.delete('[]'), uri.port || 6379, connect_timeout: 5) { true }
rescue SystemCallError, SocketError
  false
end

def wait_for(name)
  attempt = 1
  until yield
    if Process.clock_gettime(Process::CLOCK_MONOTONIC) > DEADLINE
      abort "[railway] FATAL: #{name} not reachable after #{LIMIT_SECONDS}s; check the #{name} service logs"
    end
    puts "[railway] waiting for #{name} (check #{attempt})"
    attempt += 1
    sleep 3
  end
  puts "[railway] #{name} is reachable"
end

wait_for('Postgres') { postgres_ready? }
# Sentinel setups have no single Redis host to check.
wait_for('Redis') { redis_ready? } if ENV['REDIS_SENTINELS'].to_s.empty?
