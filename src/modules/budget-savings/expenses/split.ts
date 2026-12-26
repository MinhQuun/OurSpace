export type SplitMethod = "equal" | "fixed" | "percentage" | "weighted";

export type SplitParticipantInput = {
  accountId: string;
  label: string;
  value?: string;
};

export type SplitShare = {
  accountId: string;
  amount: string;
};

export type SplitPreviewResult = {
  method: SplitMethod;
  currency: string;
  total: string;
  remainder: string;
  needsRemainderChoice: boolean;
  remainderAssignee?: string;
  shares: SplitShare[];
  error?: string;
};

export function currencyScale(currency: string): number {
  return currency === "VND" || currency === "JPY" ? 0 : 2;
}

export function parseMinorUnits(raw: string, currency: string): bigint | null {
  const trimmed = raw.trim();
  if (!/^[0-9]{1,16}(?:\.[0-9]{1,2})?$/.test(trimmed)) return null;
  const scale = currencyScale(currency);
  const [whole, frac = ""] = trimmed.split(".");
  if (scale === 0 && frac.length > 0 && /[1-9]/.test(frac)) return null;
  return BigInt(whole + frac.padEnd(scale, "0").slice(0, scale));
}

export function formatMinorUnits(minor: bigint, currency: string): string {
  const scale = currencyScale(currency);
  const negative = minor < 0n;
  const abs = negative ? -minor : minor;
  if (scale === 0) return (negative ? "-" : "") + abs.toString();
  const base = 10n ** BigInt(scale);
  const whole = abs / base;
  const frac = (abs % base).toString().padStart(scale, "0");
  return `${negative ? "-" : ""}${whole.toString()}.${frac}`;
}

function parseScaledDecimal(raw: string, decimals: number): bigint | null {
  const trimmed = raw.trim();
  if (!new RegExp(`^[0-9]{1,8}(?:\\.[0-9]{1,${decimals}})?$`).test(trimmed)) {
    return null;
  }
  const [whole, frac = ""] = trimmed.split(".");
  return BigInt(whole + frac.padEnd(decimals, "0").slice(0, decimals));
}

/**
 * Pure exact integer/BigInt split calculator (zero floating point).
 * OP-04: When remainder != 0 and no remainderAssignee is explicitly provided,
 * sets needsRemainderChoice = true and does NOT auto-assign the remainder.
 */
export function computeExactSplit(
  totalRaw: string,
  currency: string,
  method: SplitMethod,
  participants: SplitParticipantInput[],
  remainderAssignee?: string,
): SplitPreviewResult {
  const totalMinor = parseMinorUnits(totalRaw, currency);
  const empty: SplitPreviewResult = {
    method,
    currency,
    total: totalRaw,
    remainder: "0",
    needsRemainderChoice: false,
    shares: [],
  };
  if (totalMinor === null || totalMinor <= 0n) {
    return { ...empty, error: "Số tiền tổng không hợp lệ theo đơn vị tiền tệ." };
  }
  if (participants.length === 0) {
    return { ...empty, error: "Cần ít nhất một người chịu chi phí." };
  }
  const seen = new Set<string>();
  for (const p of participants) {
    if (!p.accountId || seen.has(p.accountId)) {
      return { ...empty, error: "Danh sách người tham gia bị trùng hoặc trống." };
    }
    seen.add(p.accountId);
  }

  if (method === "fixed") {
    let sum = 0n;
    const shares: SplitShare[] = [];
    for (const p of participants) {
      const m = parseMinorUnits(p.value ?? "", currency);
      if (m === null || m <= 0n) {
        return { ...empty, error: `Số tiền cố định không hợp lệ cho ${p.label}.` };
      }
      sum += m;
      shares.push({ accountId: p.accountId, amount: formatMinorUnits(m, currency) });
    }
    if (sum !== totalMinor) {
      return {
        ...empty,
        shares,
        error: `Tổng phân bổ (${formatMinorUnits(sum, currency)}) chưa khớp tổng chi (${formatMinorUnits(totalMinor, currency)}).`,
      };
    }
    return {
      method,
      currency,
      total: formatMinorUnits(totalMinor, currency),
      remainder: "0",
      needsRemainderChoice: false,
      shares,
    };
  }

  const weights: { accountId: string; weight: bigint }[] = [];
  let sumWeight = 0n;
  for (const p of participants) {
    if (method === "equal") {
      weights.push({ accountId: p.accountId, weight: 1n });
      sumWeight += 1n;
    } else {
      const w = parseScaledDecimal(p.value ?? "", 4);
      if (w === null || w <= 0n) {
        return {
          ...empty,
          error:
            method === "percentage"
              ? `Phần trăm không hợp lệ cho ${p.label}.`
              : `Trọng số không hợp lệ cho ${p.label}.`,
        };
      }
      weights.push({ accountId: p.accountId, weight: w });
      sumWeight += w;
    }
  }
  if (method === "percentage" && sumWeight !== 1000000n) {
    return { ...empty, error: "Tổng phần trăm phải bằng đúng 100%." };
  }

  let baseSum = 0n;
  const baseShares = weights.map((w) => {
    const share = (totalMinor * w.weight) / sumWeight;
    baseSum += share;
    return { accountId: w.accountId, minor: share };
  });
  const remainder = totalMinor - baseSum;

  if (remainder > 0n) {
    if (remainderAssignee && seen.has(remainderAssignee)) {
      let applied = false;
      const shares = baseShares.map((s) => {
        if (s.accountId === remainderAssignee && !applied) {
          applied = true;
          return {
            accountId: s.accountId,
            amount: formatMinorUnits(s.minor + remainder, currency),
          };
        }
        return { accountId: s.accountId, amount: formatMinorUnits(s.minor, currency) };
      });
      return {
        method,
        currency,
        total: formatMinorUnits(totalMinor, currency),
        remainder: formatMinorUnits(remainder, currency),
        remainderAssignee,
        needsRemainderChoice: false,
        shares,
      };
    }
    return {
      method,
      currency,
      total: formatMinorUnits(totalMinor, currency),
      remainder: formatMinorUnits(remainder, currency),
      needsRemainderChoice: true,
      shares: baseShares.map((s) => ({
        accountId: s.accountId,
        amount: formatMinorUnits(s.minor, currency),
      })),
    };
  }

  return {
    method,
    currency,
    total: formatMinorUnits(totalMinor, currency),
    remainder: "0",
    needsRemainderChoice: false,
    shares: baseShares.map((s) => ({
      accountId: s.accountId,
      amount: formatMinorUnits(s.minor, currency),
    })),
  };
}
