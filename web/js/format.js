/** Text formats for commit dates, hashes and sizes. */

const DAY_MS = 86_400_000;
const SIZE_UNITS = ['KB', 'MB', 'GB'];
const formatters = new Map();

/** Formats a commit time as "Today HH:mm", "Yesterday HH:mm" or the locale's short date and time, by calendar days in the time zone. */
export function formatDate(timeSeconds, nowMs, { locale, timeZone } = {}) {
  const time = timeSeconds * 1000;
  const date = calendarParts(time, timeZone);
  const today = calendarParts(nowMs, timeZone);
  const clock = `${pad(date.hour)}:${pad(date.minute)}`;
  if (sameDay(date, today)) return `Today ${clock}`;
  // date-only arithmetic in UTC, so the day before is a calendar day whatever the zone's offsets
  const yesterday = calendarParts(Date.UTC(today.year, today.month - 1, today.day) - DAY_MS, 'UTC');
  if (sameDay(date, yesterday)) return `Yesterday ${clock}`;
  return formatter(locale, { dateStyle: 'short', timeStyle: 'short', timeZone }).format(time);
}

/** Returns the first 8 characters of a hash. */
export function shortHash(hash) {
  return hash.slice(0, 8);
}

/** Formats a byte count in bytes below 1 KB, else in KB, MB or GB with one decimal, in steps of 1,024. */
export function formatSize(bytes) {
  if (bytes < 1024) return `${bytes} B`;
  let value = bytes / 1024;
  let unit = 0;
  while (value >= 1024 && unit < SIZE_UNITS.length - 1) {
    value /= 1024;
    unit++;
  }
  return `${value.toFixed(1)} ${SIZE_UNITS[unit]}`;
}

function calendarParts(time, timeZone) {
  const options = { year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric', hourCycle: 'h23', timeZone };
  const parts = {};
  for (const { type, value } of formatter('en-US-u-nu-latn', options).formatToParts(time)) {
    if (type !== 'literal') parts[type] = Number(value);
  }
  return parts;
}

function sameDay(a, b) {
  return a.year === b.year && a.month === b.month && a.day === b.day;
}

function pad(number) {
  return String(number).padStart(2, '0');
}

function formatter(locale, options) {
  const key = JSON.stringify([locale, options]);
  if (!formatters.has(key)) formatters.set(key, new Intl.DateTimeFormat(locale, options));
  return formatters.get(key);
}
