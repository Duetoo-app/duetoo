-- Spec 058 — App version / forced-update control + anonymous crash tracking tables.

CREATE TABLE IF NOT EXISTS app_releases (
  platform TEXT PRIMARY KEY CHECK (platform IN ('macos', 'android', 'windows')),
  latest_version TEXT NOT NULL,
  min_supported_version TEXT NOT NULL,
  download_url TEXT NOT NULL,
  release_notes_en TEXT NOT NULL DEFAULT '',
  release_notes_ar TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

INSERT OR IGNORE INTO app_releases (
  platform, latest_version, min_supported_version, download_url, release_notes_en, release_notes_ar
) VALUES
  (
    'macos',
    '1.0.0',
    '1.0.0',
    'https://github.com/Duetoo-app/duetoo/releases/latest/download/Duetoo.dmg',
    'Initial release with bilingual onboarding, extended display, reverse cast, file drop, and universal clipboard.',
    'الإصدار الأول: ترحيب ثنائي اللغة، شاشة ممتدة، تحكم في الأندرويد، نقل ملفات، وحافظة مشتركة.'
  ),
  (
    'android',
    '1.0.0',
    '1.0.0',
    'https://github.com/Duetoo-app/duetoo/releases/latest',
    'Initial Android receiver with zero Google Play Services dependency.',
    'الإصدار الأول لتطبيق الأندرويد — يعمل بدون خدمات جوجل.'
  );

CREATE TABLE IF NOT EXISTS crash_reports (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  host_id TEXT NOT NULL,
  platform TEXT NOT NULL,
  app_version TEXT NOT NULL,
  os_version TEXT NOT NULL,
  reason TEXT NOT NULL,
  detail TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_crash_reports_version ON crash_reports (platform, app_version, created_at);
