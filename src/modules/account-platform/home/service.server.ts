import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "../auth/provider.server";

export const HOME_WIDGET_IDS = [
  "couple_summary",
  "upcoming_events",
  "recent_memories",
  "goals_progress",
  "unread_notifications",
] as const;

export type HomeWidgetId = (typeof HOME_WIDGET_IDS)[number];

export type HomeWidgetPreference = {
  id: HomeWidgetId;
  enabled: boolean;
};

export type HomeDashboard = {
  preferences: {
    version: number;
    widgets: HomeWidgetPreference[];
  };
  spaceState: "active" | "disconnecting" | "frozen" | null;
  coupleSummary: {
    spaceId: string | null;
    spaceState: string | null;
    title?: string | null;
    accent?: string | null;
    hasCoverMedia?: boolean;
    coverMediaRef?: string | null;
    coverMediaAccessible?: boolean;
    anniversaryId?: string | null;
    anniversaryName?: string | null;
    anniversaryDate?: string | null;
    anniversaryTimezone?: string | null;
    anniversaryFeb29Policy?: string | null;
  } | null;
  upcomingEvents: {
    totalCount: number;
    items: Array<{
      id: string;
      title: string;
      category: string;
      status: string;
      isAllDay: boolean;
      startDate: string;
      endDate: string | null;
      startAt: string | null;
      timeZone: string | null;
    }>;
  } | null;
  recentMemories: {
    totalCount: number;
    items: Array<{
      id: string;
      kind: "photobook" | "diary" | "moment";
      module: "M01" | "M08";
      title: string;
      status: string;
      updatedAt: string;
      href: string;
    }>;
  } | null;
  goalsProgress: {
    activeCount: number;
    completedCount: number;
    items: Array<{
      id: string;
      title: string;
      state: string;
      method: string;
      currentValue: number | null;
      unavailable?: boolean;
      target: number | null;
      unit: string | null;
      outcomeMet: boolean | null;
      deadlineDate: string | null;
    }>;
  } | null;
  unreadNotifications: {
    unreadCount: number;
    items: Array<{
      id: string;
      notificationType: string;
      sourceModule: string | null;
      titleKey: string | null;
      linkHref: string | null;
      priority: string;
      createdAt: string;
    }>;
  } | null;
};

export type UpdateHomeWidgetsInput = {
  commandId: string;
  version: number;
  widgets: HomeWidgetPreference[];
};

const uuid = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);

function digest(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(session).digest("hex");
}

function isValidWidgets(value: unknown): value is HomeWidgetPreference[] {
  if (!Array.isArray(value) || value.length !== HOME_WIDGET_IDS.length)
    return false;
  const seen = new Set<string>();
  for (const item of value) {
    if (
      !item ||
      typeof item !== "object" ||
      Array.isArray(item) ||
      Object.keys(item).length !== 2
    )
      return false;
    const rec = item as Record<string, unknown>;
    if (
      typeof rec.id !== "string" ||
      !(HOME_WIDGET_IDS as readonly string[]).includes(rec.id) ||
      seen.has(rec.id) ||
      typeof rec.enabled !== "boolean"
    )
      return false;
    seen.add(rec.id);
  }
  return seen.size === HOME_WIDGET_IDS.length;
}

export class HomeService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async dashboard(session: string): Promise<HomeDashboard | null> {
    const result = await this.db.query<{ dashboard: HomeDashboard | null }>(
      "SELECT app_internal.read_home_dashboard($1) AS dashboard",
      [digest(session)],
    );
    return result.rows[0]?.dashboard ?? null;
  }

  async updateWidgets(
    session: string,
    input: UpdateHomeWidgetsInput,
  ): Promise<{ version: number }> {
    const hash = digest(session);
    if (
      !input ||
      typeof input !== "object" ||
      Array.isArray(input) ||
      Object.keys(input).some(
        (k) => !["commandId", "version", "widgets"].includes(k),
      ) ||
      !uuid(input.commandId) ||
      !Number.isSafeInteger(input.version) ||
      input.version < 0 ||
      !isValidWidgets(input.widgets)
    )
      throw new AuthProviderError("invalid_input");

    const normalized = input.widgets.map((w) => ({
      id: w.id,
      enabled: w.enabled,
    }));
    const result = await this.db.query<{ version: string }>(
      "SELECT app_internal.update_home_widgets($1,$2,$3,$4::jsonb) AS version",
      [hash, input.commandId, input.version, JSON.stringify(normalized)],
    );
    return { version: Number(result.rows[0].version) };
  }
}
