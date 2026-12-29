import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProvider, AuthProviderError } from "../auth/provider.server";
import { SessionService, type SecondFactor } from "../auth/session.server";

export type AccountLifecycleStatus = {
  accountId: string;
  accountState: string;
  reportedDeleted: false;
  activeSpace: {
    id: string;
    state: string;
    version: string;
    partnerId: string;
  } | null;
  latestRequest: {
    id: string;
    requestType: "deactivate" | "delete_request";
    status: "active_deactivated" | "pending_policy_lock" | "processing";
    policyLockReason: string | null;
    disconnectedSpaceId: string | null;
    requestedAt: string;
  } | null;
  policyLock: {
    finalPurgeBlocked: boolean;
    policyIds: string[];
    reason: string;
  };
  impact: {
    ownedResources: number;
    sharedPhotobooks: number;
    publishedPhotobooksPreserved: number;
    confirmedObligationsPreserved: number;
    sealedCapsulesPausedOnDelete: number;
    activeSessionsToRevoke: number;
  };
};

export type AccountLifecycleActionResult = {
  requestId: string;
  accountState: string;
  status: string;
  policyLockReason?: string;
  disconnectedSpaceId?: string | null;
  revokedGrantsCount?: number;
  sessionsRevoked?: number;
  reportedDeleted: false;
};

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function digest(token: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(token) ||
    Buffer.from(token, "base64url").toString("base64url") !== token
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(token).digest("hex");
}

export class AccountLifecycleService {
  private readonly sessions: SessionService;
  constructor(
    private readonly db: ReturnType<typeof createDatabase>,
    private readonly provider: AuthProvider,
  ) {
    this.sessions = new SessionService(db, provider);
  }

  private async verifyStepUp(
    token: string,
    credentials: { email: string; password: string },
    factor?: SecondFactor,
  ) {
    const actor = await this.sessions.actor(token);
    if (!actor) throw new AuthProviderError("denied");
    let proof = await this.provider.signIn(
      credentials.email,
      credentials.password,
    );
    const identity = await this.provider.identity(proof.accessToken);
    if (identity.id !== actor) throw new AuthProviderError("denied");
    if (identity.mfaRequired) {
      if (!factor) throw new AuthProviderError("mfa_required");
      if (factor.method === "recovery") {
        proof = await this.provider.verifyRecoveryCode(
          proof.accessToken,
          factor.code,
        );
      } else {
        const id = factor.factorId ?? identity.totpFactorIds[0];
        if (!id || !identity.totpFactorIds.includes(id))
          throw new AuthProviderError("denied");
        const challenge = await this.provider.challengeTotp(
          proof.accessToken,
          id,
        );
        proof = await this.provider.verifyTotp(
          proof.accessToken,
          id,
          challenge,
          factor.code,
        );
      }
    }
    return proof.accessToken;
  }

  async status(token: string): Promise<AccountLifecycleStatus> {
    if (!(await this.sessions.actor(token)))
      throw new AuthProviderError("denied");
    const result = await this.db.query<{ data: AccountLifecycleStatus }>(
      "SELECT app_internal.read_account_lifecycle_status($1) AS data",
      [digest(token)],
    );
    const data = result.rows[0]?.data;
    if (!data) throw new AuthProviderError("denied");
    return data;
  }

  async deactivate(
    token: string,
    credentials: { email: string; password: string },
    commandId: string,
    confirmed: boolean,
    factor?: SecondFactor,
  ): Promise<AccountLifecycleActionResult> {
    if (!uuidPattern.test(commandId) || confirmed !== true)
      throw new AuthProviderError("invalid_input");
    const accessToken = await this.verifyStepUp(token, credentials, factor);
    const result = await this.db.query<{ data: AccountLifecycleActionResult }>(
      "SELECT app_internal.deactivate_my_account($1,$2,$3,$4) AS data",
      [digest(token), accessToken, commandId, confirmed],
    );
    const data = result.rows[0]?.data;
    if (!data) throw new AuthProviderError("denied");
    return data;
  }

  async requestDeletion(
    token: string,
    credentials: { email: string; password: string },
    commandId: string,
    confirmed: boolean,
    factor?: SecondFactor,
  ): Promise<AccountLifecycleActionResult> {
    if (!uuidPattern.test(commandId) || confirmed !== true)
      throw new AuthProviderError("invalid_input");
    const accessToken = await this.verifyStepUp(token, credentials, factor);
    const result = await this.db.query<{ data: AccountLifecycleActionResult }>(
      "SELECT app_internal.request_account_deletion($1,$2,$3,$4) AS data",
      [digest(token), accessToken, commandId, confirmed],
    );
    const data = result.rows[0]?.data;
    if (!data) throw new AuthProviderError("denied");
    return data;
  }
}
