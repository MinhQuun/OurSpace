import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "../auth/provider.server";

export type BasePermissionInspection = {
  resource_id: string;
  resource_version: string;
  role: "owner" | "editor" | "commenter" | "viewer";
  base_read_allowed: boolean;
  read_reason:
    | "source_deleted"
    | "domain_conditions_required"
    | "base_acl_allowed"
    | "denied";
};

export type EffectivePermissionInspection = BasePermissionInspection & {
  module: string;
  kind: string;
  access_mode: string;
  space_state: string | null;
  is_frozen: boolean;
  can_view: boolean;
  can_edit: boolean;
  can_comment: boolean;
  can_react: boolean;
  can_download: boolean;
  can_share: boolean;
  can_export: boolean;
  can_restore: boolean;
  requires_domain_policy: boolean;
  linked_resources_independent: boolean;
};

export type SharingOption = {
  resource_version: string;
  space_id: string;
  recipient_id: string;
  recipient_name: string | null;
  role: "viewer" | "commenter" | "editor";
};
export type ResourceGrant = {
  grant_id: string;
  resource_version: string;
  grantee_id: string;
  recipient_id: string;
  recipient_name: string | null;
  space_id: string;
  space_state: string;
  role: string;
  granted_at: Date;
};
export type PrivacyOverviewItem = {
  resource_id: string;
  module: string;
  kind: string;
  access_mode: string;
  grant_id: string;
  grantee_id: string;
  recipient_id: string;
  recipient_name: string | null;
  role: string;
  space_id: string;
  space_state: string;
  granted_at: Date;
  has_more: boolean;
};
type Mutation = {
  commandId: string;
  resourceId: string;
  version: number;
  confirmed: boolean;
};
function hash(token: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(token) ||
    Buffer.from(token, "base64url").toString("base64url") !== token
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(token).digest("hex");
}
function ids(...values: string[]) {
  if (
    values.some(
      (value) =>
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
          value,
        ),
    )
  )
    throw new AuthProviderError("invalid_input");
}
function mutation(input: Mutation) {
  ids(input.commandId, input.resourceId);
  if (
    !Number.isSafeInteger(input.version) ||
    input.version < 1 ||
    input.confirmed !== true
  )
    throw new AuthProviderError("invalid_input");
}

/** Base ACL metadata only. Domain permissions must still be resolved separately. */
export class PermissionService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async inspect(
    token: string,
    resourceId: string,
  ): Promise<BasePermissionInspection | null> {
    const sessionHash = hash(token);
    ids(resourceId);
    // Session and object access are evaluated together in the database on every call.
    const result = await this.db.query<BasePermissionInspection>(
      "SELECT resource_id,resource_version,role,base_read_allowed,read_reason FROM app_internal.inspect_resource_access($1,$2)",
      [sessionHash, resourceId],
    );
    return result.rows[0] ?? null;
  }
  async inspectEffective(
    token: string,
    resourceId: string,
  ): Promise<EffectivePermissionInspection | null> {
    const sessionHash = hash(token);
    ids(resourceId);
    const result = await this.db.query<EffectivePermissionInspection>(
      `SELECT resource_id,resource_version,module,kind,access_mode,role,space_state,
        is_frozen,base_read_allowed,read_reason,can_view,can_edit,can_comment,
        can_react,can_download,can_share,can_export,can_restore,
        requires_domain_policy,linked_resources_independent
       FROM app_internal.inspect_effective_resource_access($1,$2)`,
      [sessionHash, resourceId],
    );
    return result.rows[0] ?? null;
  }
  async grants(token: string, resourceId: string) {
    ids(resourceId);
    return (
      await this.db.query<ResourceGrant>(
        "SELECT grant_id,resource_version,grantee_id,recipient_id,recipient_name,space_id,space_state,role,granted_at FROM app_internal.list_owned_resource_grants_detailed($1,$2)",
        [hash(token), resourceId],
      )
    ).rows;
  }
  async privacyOverview(token: string): Promise<{
    items: Omit<PrivacyOverviewItem, "has_more">[];
    hasMore: boolean;
  }> {
    const rows = (
      await this.db.query<PrivacyOverviewItem>(
        `SELECT resource_id,module,kind,access_mode,grant_id,grantee_id,
          recipient_id,recipient_name,role,space_id,space_state,granted_at,has_more
         FROM app_internal.list_my_privacy_overview($1)`,
        [hash(token)],
      )
    ).rows;
    const hasMore = rows.some((row) => row.has_more === true);
    const items = rows.map((row) => {
      const { has_more: _ignored, ...rest } = row;
      void _ignored;
      return rest;
    });
    return { items, hasMore };
  }
  async grant(
    token: string,
    input: Mutation & {
      spaceId: string;
      recipientId: string;
      role: "viewer" | "commenter" | "editor";
    },
  ) {
    mutation(input);
    ids(input.spaceId, input.recipientId);
    if (!["viewer", "commenter", "editor"].includes(input.role))
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.issue_resource_grant($1,$2,$3,$4,$5,$6,$7,$8) AS id",
      [
        hash(token),
        input.commandId,
        input.resourceId,
        input.spaceId,
        input.recipientId,
        input.role,
        input.version,
        input.confirmed,
      ],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { grantId: result.rows[0].id };
  }
  async revoke(token: string, input: Mutation & { grantId: string }) {
    mutation(input);
    ids(input.grantId);
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,$5,$6) AS id",
      [
        hash(token),
        input.commandId,
        input.resourceId,
        input.grantId,
        input.version,
        input.confirmed,
      ],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { grantId: result.rows[0].id };
  }

  async options(token: string, resourceId: string) {
    ids(resourceId);
    return (
      await this.db.query<SharingOption>(
        "SELECT resource_version,space_id,recipient_id,recipient_name,role FROM app_internal.resource_sharing_options($1,$2)",
        [hash(token), resourceId],
      )
    ).rows;
  }
}
