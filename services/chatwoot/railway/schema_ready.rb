# Exits 0 once every migration shipped in this image is recorded in the database.
#
# Read-only on purpose. `rails db:abort_if_pending_migrations` creates the
# schema_migrations and ar_internal_metadata tables in an empty database, and
# db:chatwoot_prepare takes ar_internal_metadata as "already installed": it then
# skips the schema load, replays every old migration and fails the deployment.
require 'pg'

def connect
  url = ENV['DATABASE_URL'].to_s
  return PG.connect(url) unless url.empty?

  PG.connect(
    host: ENV.fetch('POSTGRES_HOST', 'localhost'),
    port: ENV.fetch('POSTGRES_PORT', '5432'),
    user: ENV.fetch('POSTGRES_USERNAME', 'postgres'),
    password: ENV.fetch('POSTGRES_PASSWORD', ''),
    dbname: ENV.fetch('POSTGRES_DATABASE', 'chatwoot_production'),
    connect_timeout: 5
  )
end

shipped = Dir['/app/db/migrate/*.rb'].map { |path| File.basename(path)[/\A\d+/] }.compact
abort 'no migrations found in /app/db/migrate' if shipped.empty?

begin
  applied = connect.exec('SELECT version FROM schema_migrations').column_values(0)
rescue PG::ConnectionBad, PG::UndefinedTable => e
  abort e.message.lines.first.to_s.strip
end

pending = shipped - applied
abort "#{pending.size} migrations pending" if pending.any?
