export type AnniversaryDateSource = {
  original_date: string;
  local_today: string;
  yearly: boolean;
  feb_29_policy: "feb_28" | "mar_1";
};

function dateParts(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const [year, month, day] = value.split("-").map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  return date.toISOString().slice(0, 10) === value ? { year, month, day } : null;
}

function dayNumber(value: string) {
  const parts = dateParts(value);
  return parts ? Date.UTC(parts.year, parts.month - 1, parts.day) / 86_400_000 : null;
}

export function anniversaryOccurrence(source: AnniversaryDateSource): string | null {
  const original = dateParts(source.original_date);
  const today = dateParts(source.local_today);
  if (!original || !today) return null;
  if (!source.yearly) return source.original_date;
  if (today.year < original.year) return source.original_date;

  const occurrence = (year: number) => {
    if (original.month === 2 && original.day === 29) {
      const leap = new Date(Date.UTC(year, 1, 29)).getUTCDate() === 29;
      if (!leap) return `${year}-${source.feb_29_policy === "mar_1" ? "03-01" : "02-28"}`;
    }
    return `${year}-${String(original.month).padStart(2, "0")}-${String(original.day).padStart(2, "0")}`;
  };
  const current = occurrence(today.year);
  return current >= source.local_today ? current : occurrence(today.year + 1);
}

export function anniversaryYears(source: AnniversaryDateSource): number | null {
  const original = dateParts(source.original_date);
  const today = dateParts(source.local_today);
  if (!original || !today || today.year < original.year) return null;
  if (!source.yearly) return null;
  const todayNumber = dayNumber(source.local_today);
  const originalNumber = dayNumber(source.original_date);
  if (todayNumber === null || originalNumber === null || todayNumber < originalNumber)
    return null;

  const thisYearDate = anniversaryOccurrence({ ...source, local_today: `${today.year}-01-01` });
  if (!thisYearDate) return null;
  return today.year - original.year - (source.local_today < thisYearDate ? 1 : 0);
}

export function anniversaryCounter(source: AnniversaryDateSource, mode: "elapsed" | "ordinal") {
  const today = dayNumber(source.local_today);
  const original = dayNumber(source.original_date);
  if (today === null || original === null) return null;
  const difference = today - original;
  if (difference < 0) return { future: true, days: -difference };
  return { future: false, days: difference + (mode === "ordinal" ? 1 : 0) };
}
