import "server-only";
import { createHash, randomBytes } from "node:crypto";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import {
  getPhotobookTemplate,
  templateFitsOrientation,
} from "@/modules/photobooks/features/books/templates/catalog";

export type Photobook = {
  id: string;
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  status: "draft" | "published" | "archived" | "trashed";
  created_at: Date;
  updated_at: Date;
  version: string;
};

export type PhotobookSummary = Photobook & {
  opening_page_id: string | null;
  can_manage_lifecycle: boolean;
  owner_display_name: string;
  readable_page_count: number;
};
export type PhotobookPage = {
  id: string;
  pageOrder: number;
  title: string;
  accessMode?: "inherited" | "private";
  content: {
    elements: unknown[];
    background?: unknown;
    templateId?: string;
    templateSlotIds?: (string | null)[];
  };
  version: number;
  canManage?: boolean;
};
export type PhotobookRecoveryPage = Pick<
  PhotobookPage,
  "id" | "pageOrder" | "title" | "version" | "accessMode"
>;
export type PhotobookDetail = Photobook & {
  pages: PhotobookPage[];
  deletedPages: PhotobookRecoveryPage[];
  can_edit: boolean;
  can_manage_pages: boolean;
  can_manage_page_access: boolean;
  source: "draft" | "published";
  publicationId: string | null;
  sourceOptions: { draft: boolean; published: boolean };

};
export type PhotobookCreateInput = {
  commandId: string;
  title: string;
  description?: string | null;
  orientation: "portrait" | "landscape";
  theme?: "classic" | "warm" | "minimal";
  templateId?: string;
  coverMediaId?: string | null;
  shareRole?: "private" | "viewer" | "commenter" | "editor";
};

export type PhotobookPageMediaInput = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  mediaId: string;
  variantId: string | null;
  confirmed: true;
};
export type PhotobookPublishGrant = {
  grantId: string;
  granteeId: string;
  granteeName: string | null;
  canPublish: boolean;
};
export type PhotobookPublishGrantState = {
  version: string;
  grants: PhotobookPublishGrant[];
};

export type PhotobookPermissionHistoryEntry = {
  eventId: string;
  action: string;
  actorId: string;
  bookId: string;
  pageId: string | null;
  pageOrder: number | null;
  granteeId: string | null;
  granteeName: string | null;
  granteeRole: string | null;
  recordedAt: string;
};
export type PhotobookPermissionHistory = {
  totalCount: number;
  entries: PhotobookPermissionHistoryEntry[];
};
const uuid = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);

function sessionDigest(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(session).digest("hex");
}

function leaseTokenDigest(input: unknown) {
  if (!input || typeof input !== "object" || Array.isArray(input))
    throw new AuthProviderError("invalid_input");
  const value = input as Record<string, unknown>;
  if (
    Object.keys(value).length !== 1 ||
    !Object.hasOwn(value, "leaseToken") ||
    typeof value.leaseToken !== "string" ||
    !/^[A-Za-z0-9_-]{43}$/.test(value.leaseToken) ||
    Buffer.from(value.leaseToken, "base64url").toString("base64url") !==
      value.leaseToken
  )
    throw new AuthProviderError("invalid_input");
  return createHash("sha256").update(value.leaseToken).digest("hex");
}

function mapLeaseDatabaseError(error: unknown): never {
  const reason = databaseFailureReason(error);
  if (reason === "denied" || reason === "invalid_input")
    throw new AuthProviderError(reason);
  if (error instanceof AuthProviderError) throw error;
  const code = (error as { code?: string }).code;
  if (code === "22023") throw new AuthProviderError("invalid_input");
  if (code === "42501") throw new AuthProviderError("denied");
  throw error;
}

function databaseFailureReason(error: unknown): string | null {
  if (!error || typeof error !== "object") return null;
  const reason = (error as { reason?: unknown }).reason;
  return typeof reason === "string" ? reason : null;
}

export class PhotobookService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async create(session: string, input: unknown): Promise<{ id: string }> {
    const tokenHash = sessionDigest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const theme = value.theme ?? "classic";
    const templateId = value.templateId ?? "blank-canvas";
    const shareRole = value.shareRole ?? "private";
    const template =
      typeof templateId === "string" ? getPhotobookTemplate(templateId) : undefined;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "title",
            "description",
            "orientation",
            "theme",
            "templateId",
            "shareRole",
            "coverMediaId",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      typeof value.title !== "string" ||
      !value.title.trim() ||
      (value.description !== undefined &&
        value.description !== null &&
        typeof value.description !== "string") ||
      (value.orientation !== "portrait" && value.orientation !== "landscape") ||
      (theme !== "classic" && theme !== "warm" && theme !== "minimal") ||
      (shareRole !== "private" && shareRole !== "viewer" && shareRole !== "commenter" && shareRole !== "editor") ||
      (value.coverMediaId != null && !uuid(value.coverMediaId)) ||
      !template ||
      !templateFitsOrientation(template, value.orientation)
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ id: string }>(
        "SELECT app_internal.register_photobook_with_presentation($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb,$10::uuid) AS id",
        [
          tokenHash,
          value.commandId,
          value.title.trim(),
          value.description ?? null,
          value.orientation,
          theme,
          template.id,
          shareRole,
          JSON.stringify(template.elements),
          value.coverMediaId ?? null,
        ],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("denied");
      return { id: result.rows[0].id };
    } catch (error) {
      const reason = databaseFailureReason(error);
      if (reason === "denied" || reason === "invalid_input")
        throw new AuthProviderError(reason);
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async list(session: string): Promise<PhotobookSummary[]> {
    const result = await this.db.query<PhotobookSummary>(
      "SELECT b.*, app_internal.photobook_presentation($1,b.id,'current') AS presentation FROM app_internal.list_photobook_library($1) b",
      [sessionDigest(session)],
    );
    return result.rows;
  }

  async duplicate(
    session: string,
    bookId: string,
    input: unknown,
  ): Promise<{ id: string }> {
    const tokenHash = sessionDigest(session);
    if (!uuid(bookId) || !input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some((key) => !["commandId", "expectedVersion"].includes(key)) ||
      !uuid(value.commandId) ||
      (typeof value.expectedVersion !== "number" && typeof value.expectedVersion !== "string") ||
      !/^[1-9][0-9]{0,18}$/.test(String(value.expectedVersion)) ||
      String(value.expectedVersion).length === 19 && String(value.expectedVersion) > "9223372036854775807"
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ id: string }>(
        "SELECT app_internal.duplicate_photobook($1,$2,$3,$4) AS id",
        [tokenHash, value.commandId, bookId, String(value.expectedVersion)],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("denied");
      return { id: result.rows[0].id };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied" || reason === "conflict" || reason === "invalid_input")
        throw new AuthProviderError(reason);
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async publicationHistory(
    session: string,
    bookId: string,
    before: string | null,
  ) {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      (before !== null &&
        (!/^[1-9][0-9]{0,18}$/.test(before) ||
          (before.length === 19 && before > "9223372036854775807")))
    )
      throw new AuthProviderError("invalid_input");

    const { rows } = await this.db.query<{
      id: string;
      publication_version: string;
      published_at: Date;
      published_by: string;
    }>(
      "SELECT id, publication_version::text, published_at, published_by FROM app_internal.list_owned_photobook_publications($1,$2,$3)",
      [tokenHash, bookId, before],
    );
    const oldest = rows.at(-1)?.publication_version;
    const nextBefore =
      rows.length === 25 && oldest && oldest !== "1" ? oldest : null;
    return { publications: rows, nextBefore };
  }


  async draftRevisionHistory(
    session: string,
    bookId: string,
    before: string | null,
  ) {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      (before !== null &&
        (!/^[1-9][0-9]{0,18}$/.test(before) ||
          (before.length === 19 && before > "9223372036854775807")))
    )
      throw new AuthProviderError("invalid_input");

    const { rows } = await this.db.query<{
      id: string;
      revision_number: string;
      reason: "before_restore" | "restore";
      created_at: Date;
      created_by: string;
      source_publication_id: string;
    }>(
      "SELECT id,revision_number::text,reason,created_at,created_by,source_publication_id FROM app_internal.list_owned_photobook_draft_revisions($1,$2,$3)",
      [tokenHash, bookId, before],
    );
    const oldest = rows.at(-1)?.revision_number;
    const nextBefore =
      rows.length === 25 && oldest && oldest !== "1" ? oldest : null;
    return { revisions: rows, nextBefore };
  }

  async draftRevisionPreview(
    session: string,
    bookId: string,
    revisionId: string,
  ) {
    const tokenHash = sessionDigest(session);
    if (!uuid(bookId) || !uuid(revisionId))
      throw new AuthProviderError("invalid_input");
    const { rows } = await this.db.query<{
      id: string;
      revision_number: string;
      reason: "before_restore" | "restore";
      created_at: Date;
      created_by: string;
      source_publication_id: string;
      title: string;
      description: string | null;
      orientation: "portrait" | "landscape";
      pages: PhotobookPage[];
    }>(
      "SELECT id,revision_number::text,reason,created_at,created_by,source_publication_id,title,description,orientation,pages FROM app_internal.read_owned_photobook_draft_revision($1,$2,$3)",
      [tokenHash, bookId, revisionId],
    );
    return rows[0] ?? null;
  }

  async restoreDraftRevision(
    session: string,
    bookId: string,
    revisionId: string,
    input: unknown,
  ) {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(revisionId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) => !["commandId", "expectedVersion", "confirmed"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ revision_id: string }>(
        "SELECT app_internal.restore_photobook_draft_revision($1,$2,$3,$4,$5,$6) AS revision_id",
        [
          tokenHash,
          value.commandId,
          bookId,
          revisionId,
          value.expectedVersion,
          value.confirmed,
        ],
      );
      if (!result.rows[0]?.revision_id) throw new AuthProviderError("denied");
      return { revisionId: result.rows[0].revision_id };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      if (
        error instanceof DatabaseUnavailableError &&
        ["conflict", "denied", "invalid_input"].includes(error.reason)
      )
        throw new AuthProviderError(
          error.reason as "conflict" | "denied" | "invalid_input",
        );
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async publicationPreview(
    session: string,
    bookId: string,
    publicationId: string,
  ) {
    const tokenHash = sessionDigest(session);
    if (!uuid(bookId) || !uuid(publicationId))
      throw new AuthProviderError("invalid_input");
    const { rows } = await this.db.query<{
      id: string;
      publication_version: string;
      title: string;
      description: string | null;
      orientation: "portrait" | "landscape";
      pages: PhotobookPage[];
    }>(
      "SELECT id, publication_version::text, title, description, orientation, pages FROM app_internal.read_owned_photobook_publication($1,$2,$3)",
      [tokenHash, bookId, publicationId],
    );
    return rows[0] ?? null;
  }

  async restorePublication(
    session: string,
    bookId: string,
    publicationId: string,
    input: unknown,
  ) {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(publicationId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) => !["commandId", "expectedVersion", "confirmed"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ revision_id: string }>(
        "SELECT app_internal.restore_photobook_publication($1,$2,$3,$4,$5,$6) AS revision_id",
        [
          tokenHash,
          value.commandId,
          bookId,
          publicationId,
          value.expectedVersion,
          value.confirmed,
        ],
      );
      if (!result.rows[0]?.revision_id) throw new AuthProviderError("denied");
      return { revisionId: result.rows[0].revision_id };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      if (
        error instanceof DatabaseUnavailableError &&
        ["conflict", "denied", "invalid_input"].includes(error.reason)
      )
        throw new AuthProviderError(
          error.reason as "conflict" | "denied" | "invalid_input",
        );
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async detail(
    session: string,
    bookId: string,
    source: "current" | "draft" | "published" = "current",
  ): Promise<PhotobookDetail | null> {
    const tokenHash = sessionDigest(session);
    if (!uuid(bookId) || !["current", "draft", "published"].includes(source))
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<
      PhotobookDetail & {
        publication_id: string | null;
        has_draft: boolean;
        has_published: boolean;

      }
    >("SELECT b.*, app_internal.photobook_presentation($1,b.id,b.source) AS presentation FROM app_internal.read_photobook_source($1,$2,$3) b", [
      tokenHash,
      bookId,
      source,
    ]);
    const row = result.rows[0];
    if (!row) return null;

    const manager =
      row.can_edit && row.source === "draft"
        ? await this.db.query<{
            can_manage_pages: boolean;
            can_manage_page_access: boolean;
            page_access_modes: {
              id: string;
              accessMode: "inherited" | "private";
            }[];
            deleted_pages: {
              id: string;
              pageOrder: number;
              title: string;
              version: number;
              accessMode: "inherited" | "private";
            }[];
          }>("SELECT * FROM app_internal.photobook_page_manager_state($1,$2)", [
            tokenHash,
            bookId,
          ])
        : null;
    const state = manager?.rows[0];
    const pageModes = new Map(
      (state?.page_access_modes ?? []).map((page) => [
        page.id,
        page.accessMode,
      ]),
    );
    const {
      publication_id,
      has_draft,
      has_published,

      ...detail
    } = row;
    return {
      ...detail,
      publicationId: publication_id ?? null,
      sourceOptions: {
        draft: has_draft === true,
        published: has_published === true,
      },

      can_manage_pages: state?.can_manage_pages === true,
      can_manage_page_access: state?.can_manage_page_access === true,
      deletedPages: state?.deleted_pages ?? [],
      pages: detail.pages.map((page) => ({
        ...page,
        accessMode: page.accessMode ?? pageModes.get(page.id),
        canManage: page.canManage === true && pageModes.has(page.id),
      })),
    };
  }
  async orientationRecoveryList(session: string, bookId: string) {
    if (!uuid(bookId)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        id: string;
        previous_orientation: "portrait" | "landscape";
        applied_orientation: "portrait" | "landscape";
        created_at: Date;
      }>(
        "SELECT * FROM app_internal.list_photobook_orientation_recoveries($1,$2)",
        [sessionDigest(session), bookId],
      );
      return result.rows;
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied" || reason === "invalid_input")
        throw new AuthProviderError(reason);
      const code = (error as { code?: string }).code;
      if (code === "42501") throw new AuthProviderError("denied");
      if (code === "22023") throw new AuthProviderError("invalid_input");
      throw error;
    }
  }

  async changeOrientation(session: string, bookId: string, input: unknown) {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "orientation", "confirmed"].includes(
            key,
          ),
      ) ||
      !uuid(value.commandId) ||
      typeof value.expectedVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedVersion) ||
      (value.orientation !== "portrait" && value.orientation !== "landscape") ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        orientation: "portrait" | "landscape";
        book_version: string | number;
        recovery_id: string;
      }>(
        "SELECT * FROM app_internal.set_photobook_orientation($1,$2,$3,$4,$5,$6)",
        [
          tokenHash,
          value.commandId,
          bookId,
          value.expectedVersion,
          value.orientation,
          value.confirmed,
        ],
      );
      const row = result.rows[0];
      if (!row?.recovery_id) throw new AuthProviderError("denied");
      return {
        orientation: row.orientation,
        version: String(row.book_version),
        recoveryId: row.recovery_id,
      };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied" || reason === "invalid_input")
        throw new AuthProviderError(reason);
      if (reason === "conflict") throw new AuthProviderError("conflict");
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async restoreOrientation(session: string, bookId: string, input: unknown) {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "recoveryId", "confirmed"].includes(
            key,
          ),
      ) ||
      !uuid(value.commandId) ||
      typeof value.expectedVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedVersion) ||
      !uuid(value.recoveryId) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        orientation: "portrait" | "landscape";
        book_version: string | number;
        recovery_id: string;
      }>(
        "SELECT * FROM app_internal.restore_photobook_orientation($1,$2,$3,$4,$5,$6)",
        [
          tokenHash,
          value.commandId,
          bookId,
          value.expectedVersion,
          value.recoveryId,
          value.confirmed,
        ],
      );
      const row = result.rows[0];
      if (!row?.recovery_id) throw new AuthProviderError("denied");
      return {
        orientation: row.orientation,
        version: String(row.book_version),
        recoveryId: row.recovery_id,
      };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied" || reason === "invalid_input")
        throw new AuthProviderError(reason);
      if (reason === "conflict") throw new AuthProviderError("conflict");
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async transitionLifecycle(
    session: string,
    bookId: string,
    input: unknown,
  ): Promise<{
    bookId: string;
    action: "archive" | "restore_archive" | "trash";
    trashItemId?: string;
  }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "action", "confirmed"].includes(
            key,
          ),
      ) ||
      !uuid(value.commandId) ||
      typeof value.expectedVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedVersion) ||
      !["archive", "restore_archive", "trash"].includes(String(value.action)) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    const action = value.action as "archive" | "restore_archive" | "trash";
    try {
      if (action === "trash") {
        const result = await this.db.query<{ trash_item_id: string }>(
          "SELECT app_internal.trash_photobook($1,$2,$3,$4,$5) AS trash_item_id",
          [
            tokenHash,
            value.commandId,
            bookId,
            value.expectedVersion,
            value.confirmed,
          ],
        );
        const trashItemId = result.rows[0]?.trash_item_id;
        if (!trashItemId) throw new AuthProviderError("denied");
        return { bookId, action, trashItemId };
      }

      const result = await this.db.query<{ book_id: string }>(
        "SELECT app_internal.set_photobook_archive($1,$2,$3,$4,$5,$6) AS book_id",
        [
          tokenHash,
          value.commandId,
          bookId,
          value.expectedVersion,
          action === "archive" ? "archive" : "restore",
          value.confirmed,
        ],
      );
      if (result.rows[0]?.book_id !== bookId)
        throw new AuthProviderError("denied");
      return { bookId, action };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied") throw new AuthProviderError("denied");
      if (reason === "conflict") throw new AuthProviderError("conflict");
      if (reason === "invalid_input")
        throw new AuthProviderError("invalid_input");
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001" || code === "23505")
        throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async publish(
    session: string,
    bookId: string,
    input: unknown,
  ): Promise<{ publicationId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) => !["commandId", "version", "confirmed"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.version) ||
      Number(value.version) < 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ publication_id: string }>(
        "SELECT app_internal.publish_photobook($1,$2,$3,$4,$5) AS publication_id",
        [tokenHash, value.commandId, bookId, value.version, value.confirmed],
      );
      if (!result.rows[0]?.publication_id)
        throw new AuthProviderError("denied");
      return { publicationId: result.rows[0].publication_id };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied") throw new AuthProviderError("denied");
      if (reason === "conflict") throw new AuthProviderError("conflict");
      if (reason === "invalid_input")
        throw new AuthProviderError("invalid_input");
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001" || code === "23505")
        throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async setPublishGrant(session: string, input: unknown): Promise<void> {
    const tokenHash = sessionDigest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "bookId",
            "granteeId",
            "canPublish",
            "version",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !uuid(value.bookId) ||
      !uuid(value.granteeId) ||
      typeof value.canPublish !== "boolean" ||
      !Number.isSafeInteger(value.version) ||
      Number(value.version) < 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{
        set_photobook_publish_grant: boolean;
      }>(
        "SELECT app_internal.set_photobook_publish_grant($1,$2,$3,$4,$5,$6,$7)",
        [
          tokenHash,
          value.commandId,
          value.bookId,
          value.granteeId,
          value.canPublish,
          value.version,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.set_photobook_publish_grant !== true)
        throw new AuthProviderError("denied");
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied") throw new AuthProviderError("denied");
      if (reason === "conflict") throw new AuthProviderError("conflict");
      if (reason === "invalid_input")
        throw new AuthProviderError("invalid_input");
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async publishGrantState(
    session: string,
    bookId: string,
  ): Promise<PhotobookPublishGrantState | null> {
    const tokenHash = sessionDigest(session);
    if (!uuid(bookId)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        book_version: string | number;
        grants: PhotobookPublishGrant[];
      }>("SELECT * FROM app_internal.read_photobook_publish_grants($1,$2)", [
        tokenHash,
        bookId,
      ]);
      const state = result.rows[0];
      if (!state) return null;
      if (
        !Number.isSafeInteger(Number(state.book_version)) ||
        !Array.isArray(state.grants)
      )
        throw new Error("Invalid Photobook publish-grant state");
      return { version: String(state.book_version), grants: state.grants };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async permissionHistory(
    session: string,
    bookId: string,
    limit = 20,
    offset = 0,
  ): Promise<PhotobookPermissionHistory | null> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !Number.isInteger(limit) ||
      limit < 1 ||
      limit > 100 ||
      !Number.isInteger(offset) ||
      offset < 0
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        total_count: string | number;
        entries: PhotobookPermissionHistoryEntry[];
      }>(
        "SELECT * FROM app_internal.read_photobook_permission_history($1,$2,$3,$4)",
        [tokenHash, bookId, limit, offset],
      );
      const state = result.rows[0];
      if (!state) return null;
      const totalCount = Number(state.total_count);
      if (
        !Number.isSafeInteger(totalCount) ||
        totalCount < 0 ||
        !Array.isArray(state.entries)
      )
        throw new Error("Invalid Photobook permission history");
      return { totalCount, entries: state.entries };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied" || reason === "invalid_input")
        throw new AuthProviderError(reason);
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async issueCollaborationTicket(
    session: string,
    bookId: string,
    pageId: string,
  ): Promise<{ token: string; expiresAt: string; generation: string }> {
    const sessionHash = sessionDigest(session);
    if (!uuid(bookId) || !uuid(pageId))
      throw new AuthProviderError("invalid_input");
    const token = randomBytes(32).toString("base64url");
    const ticketHash = createHash("sha256").update(token).digest("hex");
    try {
      const result = await this.db.query<{
        expires_at: Date;
        generation: string;
      }>(
        "SELECT * FROM app_internal.issue_photobook_generation_ticket($1,$2,$3,$4)",
        [sessionHash, bookId, pageId, ticketHash],
      );
      const expiresAt = result.rows[0]?.expires_at;
      if (!(expiresAt instanceof Date) || !Number.isFinite(expiresAt.getTime()))
        throw new AuthProviderError("unavailable");
      return {
        token,
        expiresAt: expiresAt.toISOString(),
        generation: result.rows[0].generation,
      };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async issuePresenceTicket(
    session: string,
    bookId: string,
  ): Promise<{ token: string; expiresAt: string }> {
    const sessionHash = sessionDigest(session);
    if (!uuid(bookId)) throw new AuthProviderError("invalid_input");
    const token = randomBytes(32).toString("base64url");
    const ticketHash = createHash("sha256").update(token).digest("hex");
    try {
      const result = await this.db.query<{
        issue_photobook_presence_ticket: Date;
      }>("SELECT app_internal.issue_photobook_presence_ticket($1,$2,$3)", [
        sessionHash,
        bookId,
        ticketHash,
      ]);
      const expiresAt = result.rows[0]?.issue_photobook_presence_ticket;
      if (!(expiresAt instanceof Date) || !Number.isFinite(expiresAt.getTime()))
        throw new AuthProviderError("unavailable");
      return { token, expiresAt: expiresAt.toISOString() };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied") throw new AuthProviderError("denied");
      if (reason === "invalid_input")
        throw new AuthProviderError("invalid_input");
      if (reason) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async updatePageText(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "title",
            "text",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      typeof value.title !== "string" ||
      value.title.trim().length < 1 ||
      typeof value.text !== "string" ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ edit_photobook_page_text: string }>(
        "SELECT app_internal.edit_photobook_page_text($1,$2,$3,$4,$5,$6,$7,$8,$9)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.title,
          value.text,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.edit_photobook_page_text !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      const reason = databaseFailureReason(error);
      if (
        reason === "denied" ||
        reason === "conflict" ||
        reason === "invalid_input"
      ) {
        throw new AuthProviderError(reason);
      }
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async updatePageLayout(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "layout",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      !value.layout ||
      typeof value.layout !== "object" ||
      Array.isArray(value.layout) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    const layout = value.layout as Record<string, unknown>;
    const keys = Object.keys(layout).sort();
    if (
      keys.join(",") !== "height,width,x,y" ||
      ![layout.x, layout.y, layout.width, layout.height].every(
        (coordinate) =>
          typeof coordinate === "number" && Number.isFinite(coordinate),
      ) ||
      Number(layout.x) < -1 ||
      Number(layout.x) > 2 ||
      Number(layout.y) < -1 ||
      Number(layout.y) > 2 ||
      Number(layout.width) < 0.02 ||
      Number(layout.width) > 2 ||
      Number(layout.height) < 0.02 ||
      Number(layout.height) > 2
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{
        update_photobook_page_element_layout: string;
      }>(
        "SELECT app_internal.update_photobook_page_element_layout($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          JSON.stringify(layout),
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.update_photobook_page_element_layout !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason) {
        if (reason === "denied") throw new AuthProviderError("denied");
        if (reason === "conflict") throw new AuthProviderError("conflict");
        if (reason === "invalid_input")
          throw new AuthProviderError("invalid_input");
        throw error;
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async acquirePageElementEditLease(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ acquired: boolean; expiresAt: string }> {
    const sessionHash = sessionDigest(session);
    const leaseHash = leaseTokenDigest(input);
    if (!uuid(bookId) || !uuid(pageId) || !uuid(elementId))
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        acquired: boolean;
        expires_at: Date | string;
      }>(
        "SELECT acquired, expires_at FROM app_internal.acquire_photobook_element_edit_lease($1,$2,$3,$4,$5)",
        [sessionHash, bookId, pageId, elementId, leaseHash],
      );
      const row = result.rows[0];
      if (!row || typeof row.acquired !== "boolean" || !row.expires_at)
        throw new AuthProviderError("denied");
      return {
        acquired: row.acquired,
        expiresAt:
          row.expires_at instanceof Date
            ? row.expires_at.toISOString()
            : row.expires_at,
      };
    } catch (error) {
      return mapLeaseDatabaseError(error);
    }
  }

  async renewPageElementEditLease(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ renewed: boolean }> {
    const sessionHash = sessionDigest(session);
    const leaseHash = leaseTokenDigest(input);
    if (!uuid(bookId) || !uuid(pageId) || !uuid(elementId))
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ renewed: boolean }>(
        "SELECT app_internal.renew_photobook_element_edit_lease($1,$2,$3,$4,$5) AS renewed",
        [sessionHash, bookId, pageId, elementId, leaseHash],
      );
      if (typeof result.rows[0]?.renewed !== "boolean")
        throw new AuthProviderError("denied");
      return { renewed: result.rows[0].renewed };
    } catch (error) {
      return mapLeaseDatabaseError(error);
    }
  }

  async releasePageElementEditLease(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ released: boolean }> {
    const sessionHash = sessionDigest(session);
    const leaseHash = leaseTokenDigest(input);
    if (!uuid(bookId) || !uuid(pageId) || !uuid(elementId))
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ released: boolean }>(
        "SELECT app_internal.release_photobook_element_edit_lease($1,$2,$3,$4,$5) AS released",
        [sessionHash, bookId, pageId, elementId, leaseHash],
      );
      if (typeof result.rows[0]?.released !== "boolean")
        throw new AuthProviderError("denied");
      return { released: result.rows[0].released };
    } catch (error) {
      return mapLeaseDatabaseError(error);
    }
  }

  async updatePageImageCrop(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "crop",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      !Object.hasOwn(value, "crop") ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    let crop: { zoom: number; x: number; y: number } | null = null;
    if (value.crop !== null) {
      if (
        !value.crop ||
        typeof value.crop !== "object" ||
        Array.isArray(value.crop)
      )
        throw new AuthProviderError("invalid_input");
      const candidate = value.crop as Record<string, unknown>;
      if (
        Object.keys(candidate).sort().join(",") !== "x,y,zoom" ||
        typeof candidate.zoom !== "number" ||
        !Number.isFinite(candidate.zoom) ||
        candidate.zoom < 1 ||
        candidate.zoom > 3 ||
        typeof candidate.x !== "number" ||
        !Number.isFinite(candidate.x) ||
        candidate.x < -1 ||
        candidate.x > 1 ||
        typeof candidate.y !== "number" ||
        !Number.isFinite(candidate.y) ||
        candidate.y < -1 ||
        candidate.y > 1
      )
        throw new AuthProviderError("invalid_input");
      crop = { zoom: candidate.zoom, x: candidate.x, y: candidate.y };
    }

    try {
      const result = await this.db.query<{
        set_photobook_page_image_crop: string;
      }>(
        "SELECT app_internal.set_photobook_page_image_crop($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          crop === null ? null : JSON.stringify(crop),
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.set_photobook_page_image_crop !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason) {
        if (reason === "denied") throw new AuthProviderError("denied");
        if (reason === "conflict") throw new AuthProviderError("conflict");
        if (reason === "invalid_input")
          throw new AuthProviderError("invalid_input");
        throw error;
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async updatePageTransform(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "rotation",
            "layerAction",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      typeof value.rotation !== "number" ||
      !Number.isFinite(value.rotation) ||
      value.rotation < -180 ||
      value.rotation > 180 ||
      !(
        typeof value.layerAction === "string" &&
        (["none", "front", "back", "forward", "backward"].includes(
          value.layerAction,
        ) ||
          /^set:\d{1,5}$/.test(value.layerAction))
      ) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });

    try {
      const result = await this.db.query<{
        update_photobook_page_element_transform: string;
      }>(
        "SELECT app_internal.update_photobook_page_element_transform($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.rotation,
          value.layerAction,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.update_photobook_page_element_transform !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason) {
        if (reason === "denied") throw new AuthProviderError("denied");
        if (reason === "conflict") throw new AuthProviderError("conflict");
        if (reason === "invalid_input")
          throw new AuthProviderError("invalid_input");
        throw error;
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async deletePageCanvasElement(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ pageId: string; commandId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !uuid(elementId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "confirmed", "leaseToken"].includes(
            key,
          ),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      value.confirmed !== true ||
      !leaseHash
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        delete_photobook_canvas_element: string;
      }>(
        "SELECT app_internal.delete_photobook_canvas_element($1,$2,$3,$4,$5,$6,$7,$8)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          elementId,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.delete_photobook_canvas_element !== pageId)
        throw new AuthProviderError("denied");
      return { pageId, commandId: value.commandId as string };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied") throw new AuthProviderError("denied");
      if (reason === "conflict") throw new AuthProviderError("conflict");
      if (reason === "invalid_input")
        throw new AuthProviderError("invalid_input");
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async restorePageCanvasElement(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "deleteCommandId",
            "elementId",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !uuid(value.deleteCommandId) ||
      !uuid(value.elementId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      value.confirmed !== true ||
      !leaseHash
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        restore_photobook_canvas_element: string;
      }>(
        "SELECT app_internal.restore_photobook_canvas_element($1,$2,$3,$4,$5,$6,$7,$8,$9)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.deleteCommandId,
          value.confirmed,
          value.elementId,
          leaseHash,
        ],
      );
      if (result.rows[0]?.restore_photobook_canvas_element !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied") throw new AuthProviderError("denied");
      if (reason === "conflict") throw new AuthProviderError("conflict");
      if (reason === "invalid_input")
        throw new AuthProviderError("invalid_input");
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async updatePageElementState(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "hidden",
            "locked",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      typeof value.hidden !== "boolean" ||
      typeof value.locked !== "boolean" ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    try {
      const result = await this.db.query<{
        set_photobook_page_element_state: string;
      }>(
        "SELECT app_internal.set_photobook_page_element_state($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.hidden,
          value.locked,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.set_photobook_page_element_state !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason) {
        if (reason === "denied") throw new AuthProviderError("denied");
        if (reason === "conflict") throw new AuthProviderError("conflict");
        if (reason === "invalid_input")
          throw new AuthProviderError("invalid_input");
        throw error;
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async addPageSticker(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "emoji",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      typeof value.emoji !== "string" ||
      !["❤️", "✨", "🌸", "🌙", "☀️", "🎈", "🌿", "⭐"].includes(value.emoji) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        add_photobook_page_sticker: string;
      }>(
        "SELECT app_internal.add_photobook_page_sticker($1,$2,$3,$4,$5,$6,$7,$8)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.emoji,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.add_photobook_page_sticker !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async replacePageSticker(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "elementId", "emoji", "confirmed"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      typeof value.emoji !== "string" ||
      !["❤️", "✨", "🌸", "🌙", "☀️", "🎈", "🌿", "⭐"].includes(value.emoji) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        replace_photobook_page_sticker: string;
      }>(
        "SELECT app_internal.replace_photobook_page_sticker($1,$2,$3,$4,$5,$6,$7,$8)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.emoji,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.replace_photobook_page_sticker !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async addPageTextElement(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "text",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      typeof value.text !== "string" ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        add_photobook_page_text_element: string;
      }>(
        "SELECT app_internal.add_photobook_page_text_element($1,$2,$3,$4,$5,$6,$7,$8)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.text,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.add_photobook_page_text_element !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason === "denied") throw new AuthProviderError("denied");
      if (reason === "conflict") throw new AuthProviderError("conflict");
      if (reason === "invalid_input")
        throw new AuthProviderError("invalid_input");
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async addPageShape(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "shape",
            "fillColor",
            "borderColor",
            "borderWidth",
            "opacity",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      !["rectangle", "ellipse"].includes(String(value.shape)) ||
      typeof value.fillColor !== "string" ||
      !/^#[0-9a-fA-F]{6}$/.test(value.fillColor) ||
      typeof value.borderColor !== "string" ||
      !/^#[0-9a-fA-F]{6}$/.test(value.borderColor) ||
      !Number.isInteger(value.borderWidth) ||
      Number(value.borderWidth) < 0 ||
      Number(value.borderWidth) > 24 ||
      typeof value.opacity !== "number" ||
      !Number.isFinite(value.opacity) ||
      value.opacity < 0 ||
      value.opacity > 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        add_photobook_canvas_shape: string;
      }>(
        "SELECT app_internal.add_photobook_canvas_shape($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.shape,
          value.fillColor,
          value.borderColor,
          value.borderWidth,
          value.opacity,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.add_photobook_canvas_shape !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async setPageShapeStyle(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !uuid(elementId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "fillColor",
            "borderColor",
            "borderWidth",
            "opacity",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      typeof value.fillColor !== "string" ||
      !/^#[0-9a-fA-F]{6}$/.test(value.fillColor) ||
      typeof value.borderColor !== "string" ||
      !/^#[0-9a-fA-F]{6}$/.test(value.borderColor) ||
      !Number.isInteger(value.borderWidth) ||
      Number(value.borderWidth) < 0 ||
      Number(value.borderWidth) > 24 ||
      typeof value.opacity !== "number" ||
      !Number.isFinite(value.opacity) ||
      value.opacity < 0 ||
      value.opacity > 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    try {
      const result = await this.db.query<{
        set_photobook_canvas_shape_style: string;
      }>(
        "SELECT app_internal.set_photobook_canvas_shape_style($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          elementId,
          value.fillColor,
          value.borderColor,
          value.borderWidth,
          value.opacity,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.set_photobook_canvas_shape_style !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = (error as { reason?: string }).reason;
      if (
        reason === "denied" ||
        reason === "conflict" ||
        reason === "invalid_input"
      ) {
        throw new AuthProviderError(reason);
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async setPageImageStyle(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !uuid(elementId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    ) {
      throw new AuthProviderError("invalid_input");
    }
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "opacity",
            "borderColor",
            "borderWidth",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      typeof value.opacity !== "number" ||
      !Number.isFinite(value.opacity) ||
      value.opacity < 0 ||
      value.opacity > 1 ||
      typeof value.borderColor !== "string" ||
      !/^#[0-9a-fA-F]{6}$/.test(value.borderColor) ||
      !Number.isInteger(value.borderWidth) ||
      Number(value.borderWidth) < 0 ||
      Number(value.borderWidth) > 24 ||
      value.confirmed !== true
    ) {
      throw new AuthProviderError("invalid_input");
    }
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    try {
      const result = await this.db.query<{
        set_photobook_canvas_image_style: string;
      }>(
        "SELECT app_internal.set_photobook_canvas_image_style($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          elementId,
          value.opacity,
          value.borderColor,
          value.borderWidth,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.set_photobook_canvas_image_style !== pageId) {
        throw new AuthProviderError("denied");
      }
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (
        reason === "denied" ||
        reason === "conflict" ||
        reason === "invalid_input"
      ) {
        throw new AuthProviderError(reason);
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async setPageBackground(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "color", "background", "confirmed"].includes(key),
      ) ||
      Object.hasOwn(value, "color") === Object.hasOwn(value, "background") ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    let background: Record<string, unknown> | null;
    if (Object.hasOwn(value, "color")) {
      if (
        value.color !== null &&
        (typeof value.color !== "string" ||
          !/^#[0-9a-fA-F]{6}$/.test(value.color))
      )
        throw new AuthProviderError("invalid_input");
      background =
        value.color === null
          ? null
          : { type: "background", color: value.color.toUpperCase() };
    } else if (value.background === null) {
      background = null;
    } else if (
      !value.background ||
      typeof value.background !== "object" ||
      Array.isArray(value.background)
    ) {
      throw new AuthProviderError("invalid_input");
    } else {
      const choice = value.background as Record<string, unknown>;
      const allowed =
        choice.type === "background"
          ? Object.keys(choice).every((key) => ["type", "color"].includes(key)) &&
            typeof choice.color === "string" &&
            /^#[0-9a-fA-F]{6}$/.test(choice.color)
          : choice.type === "pattern"
            ? Object.keys(choice).every((key) =>
                ["type", "pattern", "color", "backgroundColor"].includes(key),
              ) &&
              ["dots", "grid", "stripes"].includes(String(choice.pattern)) &&
              typeof choice.color === "string" &&
              /^#[0-9a-fA-F]{6}$/.test(choice.color) &&
              typeof choice.backgroundColor === "string" &&
              /^#[0-9a-fA-F]{6}$/.test(choice.backgroundColor)
            : choice.type === "image"
              ? Object.keys(choice).every((key) => ["type", "mediaId"].includes(key)) &&
                uuid(choice.mediaId)
              : false;
      if (!allowed) throw new AuthProviderError("invalid_input");
      background = {
        ...choice,
        ...(typeof choice.color === "string"
          ? { color: choice.color.toUpperCase() }
          : {}),
        ...(typeof choice.backgroundColor === "string"
          ? { backgroundColor: choice.backgroundColor.toUpperCase() }
          : {}),
      };
    }

    try {
      const result = await this.db.query<{
        set_photobook_page_background_choice: string;
      }>(
        "SELECT app_internal.set_photobook_page_background_choice($1,$2,$3,$4,$5,$6::jsonb,$7)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          background === null ? null : JSON.stringify(background),
          value.confirmed,
        ],
      );
      if (result.rows[0]?.set_photobook_page_background_choice !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async editPageCanvasText(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !uuid(elementId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "text",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      typeof value.text !== "string" ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    try {
      const result = await this.db.query<{
        edit_photobook_canvas_text: string;
      }>(
        "SELECT app_internal.edit_photobook_canvas_text($1,$2,$3,$4,$5,$6,$7,$8,$9)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          elementId,
          value.text,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.edit_photobook_canvas_text !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async editPageCanvasTypography(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !uuid(elementId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const families = ["Arial", "Georgia", "Trebuchet MS", "Courier New"];
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "fontFamily",
            "fontSize",
            "color",
            "textAlign",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      typeof value.fontFamily !== "string" ||
      !families.includes(value.fontFamily) ||
      !Number.isInteger(value.fontSize) ||
      Number(value.fontSize) < 8 ||
      Number(value.fontSize) > 96 ||
      typeof value.color !== "string" ||
      !/^#[0-9a-fA-F]{6}$/.test(value.color) ||
      !["left", "center", "right", "justify"].includes(
        String(value.textAlign),
      ) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    try {
      const result = await this.db.query<{
        edit_photobook_canvas_typography: string;
      }>(
        "SELECT app_internal.edit_photobook_canvas_typography($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          elementId,
          value.fontFamily,
          value.fontSize,
          value.color,
          value.textAlign,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.edit_photobook_canvas_typography !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = (error as { reason?: string }).reason;
      if (
        reason === "denied" ||
        reason === "conflict" ||
        reason === "invalid_input"
      ) {
        throw new AuthProviderError(reason);
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async placePageMedia(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "mediaId",
            "variantId",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      !uuid(value.mediaId) ||
      (value.variantId !== null && !uuid(value.variantId)) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{
        place_photobook_page_media: string;
      }>(
        "SELECT app_internal.place_photobook_page_media($1,$2,$3,$4,$5,$6,$7,$8,$9)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.mediaId,
          value.variantId,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.place_photobook_page_media !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason) {
        if (reason === "denied") throw new AuthProviderError("denied");
        if (reason === "conflict") throw new AuthProviderError("conflict");
        if (reason === "invalid_input")
          throw new AuthProviderError("invalid_input");
        throw error;
      }
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async removePageMedia(
    session: string,
    bookId: string,
    pageId: string,
    elementId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !uuid(elementId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) => !["commandId", "expectedVersion", "confirmed"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{
        unlink_photobook_page_media: string;
      }>(
        "SELECT app_internal.unlink_photobook_page_media($1,$2,$3,$4,$5,$6,$7)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          elementId,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.unlink_photobook_page_media !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason) {
        if (reason === "denied") throw new AuthProviderError("denied");
        if (reason === "conflict") throw new AuthProviderError("conflict");
        if (reason === "invalid_input")
          throw new AuthProviderError("invalid_input");
        throw error;
      }
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async shareAndPlacePageMedia(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "mediaId",
            "variantId",
            "shareMode",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.elementId) ||
      !uuid(value.mediaId) ||
      (value.variantId !== null && !uuid(value.variantId)) ||
      !["share_existing", "shared_copy"].includes(String(value.shareMode)) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{
        share_and_place_photobook_page_media: string;
      }>(
        "SELECT app_internal.share_and_place_photobook_page_media($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.mediaId,
          value.variantId,
          value.shareMode,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.share_and_place_photobook_page_media !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (reason) {
        if (reason === "denied") throw new AuthProviderError("denied");
        if (reason === "conflict") throw new AuthProviderError("conflict");
        if (reason === "invalid_input")
          throw new AuthProviderError("invalid_input");
        throw error;
      }
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001" || code === "23505")
        throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async setPageAccessMode(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "accessMode", "confirmed"].includes(
            key,
          ),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      (value.accessMode !== "inherited" && value.accessMode !== "private") ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{
        set_photobook_page_access_mode: string;
      }>(
        "SELECT app_internal.set_photobook_page_access_mode($1,$2,$3,$4,$5,$6,$7)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.accessMode,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.set_photobook_page_access_mode !== pageId)
        throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async replaceSlotPhoto(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string; commandId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    ) {
      throw new AuthProviderError("invalid_input");
    }
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "mediaId",
            "variantId",
            "reverseCommandId",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !uuid(value.elementId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !(value.reverseCommandId === undefined
        ? uuid(value.mediaId) && uuid(value.variantId)
        : uuid(value.reverseCommandId) &&
          value.mediaId === undefined &&
          value.variantId === undefined) ||
      value.confirmed !== true
    ) {
      throw new AuthProviderError("invalid_input");
    }
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    try {
      const result = await this.db.query<{
        replace_photobook_slot_photo: string;
      }>(
        "SELECT app_internal.replace_photobook_slot_photo($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.mediaId ?? null,
          value.variantId ?? null,
          value.reverseCommandId ?? null,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.replace_photobook_slot_photo !== pageId)
        throw new AuthProviderError("denied");
      return { pageId, commandId: value.commandId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (
        reason === "denied" ||
        reason === "conflict" ||
        reason === "invalid_input"
      )
        throw new AuthProviderError(reason);
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003" || code === "22P02")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async setCopyPresence(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string; commandId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    ) {
      throw new AuthProviderError("invalid_input");
    }
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "copyCommandId",
            "expectedHistoryVersion",
            "isPresent",
            "confirmed",
            "leaseToken",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !uuid(value.copyCommandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !Number.isSafeInteger(value.expectedHistoryVersion) ||
      Number(value.expectedHistoryVersion) < 1 ||
      typeof value.isPresent !== "boolean" ||
      value.confirmed !== true
    ) {
      throw new AuthProviderError("invalid_input");
    }
    const leaseHash = leaseTokenDigest({ leaseToken: value.leaseToken });
    try {
      const result = await this.db.query<{
        set_photobook_copy_presence: string;
      }>(
        "SELECT app_internal.set_photobook_copy_presence($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.copyCommandId,
          value.expectedHistoryVersion,
          value.isPresent,
          value.confirmed,
          leaseHash,
        ],
      );
      if (result.rows[0]?.set_photobook_copy_presence !== pageId)
        throw new AuthProviderError("denied");
      return { pageId, commandId: value.commandId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (
        reason === "denied" ||
        reason === "conflict" ||
        reason === "invalid_input"
      )
        throw new AuthProviderError(reason);
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003" || code === "22P02")
        throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async copyPageCanvasElement(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageId: string; elementId: string; commandId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    ) {
      throw new AuthProviderError("invalid_input");
    }
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "elementId",
            "sourceBookId",
            "sourcePageId",
            "sourceElementId",
            "expectedSourceVersion",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !uuid(value.elementId) ||
      !uuid(value.sourceBookId) ||
      !uuid(value.sourcePageId) ||
      !uuid(value.sourceElementId) ||
      value.elementId === value.sourceElementId ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !Number.isSafeInteger(value.expectedSourceVersion) ||
      Number(value.expectedSourceVersion) < 1 ||
      value.confirmed !== true
    ) {
      throw new AuthProviderError("invalid_input");
    }
    try {
      const result = await this.db.query<{
        copy_photobook_canvas_element: string;
      }>(
        "SELECT app_internal.copy_photobook_canvas_element($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedVersion,
          value.elementId,
          value.sourceBookId,
          value.sourcePageId,
          value.sourceElementId,
          value.expectedSourceVersion,
          value.confirmed,
        ],
      );
      if (result.rows[0]?.copy_photobook_canvas_element !== pageId) {
        throw new AuthProviderError("denied");
      }
      return { pageId, elementId: value.elementId, commandId: value.commandId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const reason = databaseFailureReason(error);
      if (
        reason === "denied" ||
        reason === "conflict" ||
        reason === "invalid_input"
      ) {
        throw new AuthProviderError(reason);
      }
      const code = (error as { code?: string }).code;
      if (code === "22023" || code === "22003" || code === "22P02") {
        throw new AuthProviderError("invalid_input");
      }
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async createPage(
    session: string,
    bookId: string,
    input: unknown,
  ): Promise<{ pageId: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const hasTemplate = value.templateId !== undefined;
    const hasSource = value.sourcePageId !== undefined;
    const template =
      hasTemplate && typeof value.templateId === "string"
        ? getPhotobookTemplate(value.templateId)
        : undefined;
    const allowedKeys = hasTemplate
      ? ["commandId", "expectedBookVersion", "templateId"]
      : [
          "commandId",
          "expectedBookVersion",
          "sourcePageId",
          "expectedPageVersion",
        ];
    if (
      Object.keys(value).some((key) => !allowedKeys.includes(key)) ||
      !uuid(value.commandId) ||
      typeof value.expectedBookVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedBookVersion) ||
      (hasTemplate && (!template || hasSource)) ||
      (hasSource &&
        (!uuid(value.sourcePageId) ||
          !Number.isSafeInteger(value.expectedPageVersion) ||
          Number(value.expectedPageVersion) < 1)) ||
      (!hasSource && value.expectedPageVersion !== undefined)
    )
      throw new AuthProviderError("invalid_input");

    try {
      if (template) {
        const result = await this.db.query<{
          create_photobook_page_from_template: string;
        }>(
          "SELECT app_internal.create_photobook_page_from_template($1,$2,$3,$4,$5,$6::jsonb)",
          [
            tokenHash,
            value.commandId,
            bookId,
            value.expectedBookVersion,
            template.id,
            JSON.stringify(template.elements),
          ],
        );
        const pageId = result.rows[0]?.create_photobook_page_from_template;
        if (!pageId) throw new AuthProviderError("denied");
        return { pageId };
      }

      const result = await this.db.query<{ create_photobook_page: string }>(
        "SELECT app_internal.create_photobook_page($1,$2,$3,$4,$5,$6)",
        [
          tokenHash,
          value.commandId,
          bookId,
          value.expectedBookVersion,
          hasSource ? value.sourcePageId : null,
          hasSource ? value.expectedPageVersion : null,
        ],
      );
      const pageId = result.rows[0]?.create_photobook_page;
      if (!pageId) throw new AuthProviderError("denied");
      return { pageId };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async applyTemplateToPage(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ recoveryId: string; pageVersion: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const template =
      typeof value.templateId === "string"
        ? getPhotobookTemplate(value.templateId)
        : undefined;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedBookVersion",
            "expectedPageVersion",
            "templateId",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      typeof value.expectedBookVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedBookVersion) ||
      !Number.isSafeInteger(value.expectedPageVersion) ||
      Number(value.expectedPageVersion) < 1 ||
      !template ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        recovery_id: string;
        page_version: number | string;
      }>(
        "SELECT recovery_id,page_version FROM app_internal.apply_photobook_template_to_page($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedBookVersion,
          value.expectedPageVersion,
          template.id,
          JSON.stringify(template.elements),
          value.confirmed,
        ],
      );
      const row = result.rows[0];
      if (!row?.recovery_id || row.page_version === undefined)
        throw new AuthProviderError("denied");
      return {
        recoveryId: row.recovery_id,
        pageVersion: Number(row.page_version),
      };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async restoreTemplatePage(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<{ pageVersion: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedBookVersion",
            "expectedPageVersion",
            "recoveryId",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      typeof value.expectedBookVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedBookVersion) ||
      !Number.isSafeInteger(value.expectedPageVersion) ||
      Number(value.expectedPageVersion) < 1 ||
      !uuid(value.recoveryId) ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        recovery_id: string;
        page_version: number | string;
      }>(
        "SELECT recovery_id,page_version FROM app_internal.restore_photobook_page_template($1,$2,$3,$4,$5,$6,$7,$8)",
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.recoveryId,
          value.expectedBookVersion,
          value.expectedPageVersion,
          value.confirmed,
        ],
      );
      const row = result.rows[0];
      if (!row?.recovery_id || row.page_version === undefined)
        throw new AuthProviderError("denied");
      return { pageVersion: Number(row.page_version) };
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }

  async reorderPages(
    session: string,
    bookId: string,
    input: unknown,
  ): Promise<void> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const pages = value.pages;
    if (
      Object.keys(value).some(
        (key) => !["commandId", "expectedBookVersion", "pages"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      typeof value.expectedBookVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedBookVersion) ||
      !Array.isArray(pages) ||
      pages.length < 1 ||
      pages.some(
        (page) =>
          !page ||
          typeof page !== "object" ||
          Array.isArray(page) ||
          Object.keys(page).some((key) => !["id", "version"].includes(key)) ||
          !uuid((page as Record<string, unknown>).id) ||
          !Number.isSafeInteger((page as Record<string, unknown>).version) ||
          Number((page as Record<string, unknown>).version) < 1,
      ) ||
      new Set(pages.map((page) => (page as Record<string, unknown>).id))
        .size !== pages.length
    )
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ reorder_photobook_pages: boolean }>(
        "SELECT app_internal.reorder_photobook_pages($1,$2,$3,$4,$5)",
        [
          tokenHash,
          value.commandId,
          bookId,
          value.expectedBookVersion,
          JSON.stringify(pages),
        ],
      );
      if (!result.rows[0]?.reorder_photobook_pages)
        throw new AuthProviderError("denied");
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
  async deletePage(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<void> {
    await this.pageRecoveryCommand(
      "delete_photobook_page",
      session,
      bookId,
      pageId,
      input,
    );
  }

  async restorePage(
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<void> {
    await this.pageRecoveryCommand(
      "restore_photobook_page",
      session,
      bookId,
      pageId,
      input,
    );
  }

  private async pageRecoveryCommand(
    functionName: "delete_photobook_page" | "restore_photobook_page",
    session: string,
    bookId: string,
    pageId: string,
    input: unknown,
  ): Promise<void> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(bookId) ||
      !uuid(pageId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedBookVersion",
            "expectedPageVersion",
            "confirmed",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      typeof value.expectedBookVersion !== "string" ||
      !/^[1-9]\d*$/.test(value.expectedBookVersion) ||
      !Number.isSafeInteger(value.expectedPageVersion) ||
      Number(value.expectedPageVersion) < 1 ||
      value.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<Record<string, string>>(
        `SELECT app_internal.${functionName}($1,$2,$3,$4,$5,$6,$7) AS page_id`,
        [
          tokenHash,
          value.commandId,
          bookId,
          pageId,
          value.expectedBookVersion,
          value.expectedPageVersion,
          value.confirmed,
        ],
      );
      if (!result.rows[0]?.page_id) throw new AuthProviderError("denied");
    } catch (error) {
      if (error instanceof AuthProviderError) throw error;
      const code = (error as { code?: string }).code;
      if (code === "22023") throw new AuthProviderError("invalid_input");
      if (code === "40001") throw new AuthProviderError("conflict");
      if (code === "42501") throw new AuthProviderError("denied");
      throw error;
    }
  }
}
