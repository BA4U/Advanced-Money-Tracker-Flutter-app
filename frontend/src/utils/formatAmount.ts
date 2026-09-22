/**
 * Formats a money value with decimals only when they carry a value:
 * 50 -> "50", 50.25 -> "50.25", 1234.5 -> "1,234.5".
 *
 * Mirrors Formatters.number in the Flutter app (lib/core/utils/formatters.dart)
 * so the same amount reads the same way on web and on mobile.
 */
export function formatAmount(value: number, locale = 'en-IN'): string {
  return (value || 0).toLocaleString(locale, {
    minimumFractionDigits: 0,
    maximumFractionDigits: 2,
  });
}
