export const REACTION_TYPES = [
  { id: "love", label: "Love", labelVi: "Yêu thích", symbol: "❤️" },
  { id: "adore", label: "Adore", labelVi: "Trân quý", symbol: "🥰" },
  { id: "haha", label: "Haha", labelVi: "Vui vẻ", symbol: "😄" },
  { id: "touched", label: "Touched", labelVi: "Xúc động", symbol: "🥹" },
  { id: "celebrate", label: "Celebrate", labelVi: "Chúc mừng", symbol: "🎉" },
  { id: "special", label: "Special", labelVi: "Đặc biệt", symbol: "✨" },
] as const;

export type ReactionTypeId = (typeof REACTION_TYPES)[number]["id"];

export const INTERACTION_MODES = [
  { id: "both", label: "Cả cảm xúc và bình luận" },
  { id: "reactions_only", label: "Chỉ thả cảm xúc" },
  { id: "comments_only", label: "Chỉ bình luận" },
  { id: "read_only", label: "Chỉ đọc" },
] as const;

export type InteractionMode = (typeof INTERACTION_MODES)[number]["id"];

export const SOURCE_MODULE_TARGETS = {
  M01: ["photobook", "page", "diary"],
  M02: ["media", "album"],
  M03: ["place", "visit", "date_plan"],
  M04: ["trip", "activity"],
  M05: ["event", "anniversary"],
  M06: ["wish", "goal", "achievement"],
  M07: ["expense", "budget", "fund"],
  M08: ["moment", "milestone", "letter", "surprise", "time_capsule"],
} as const;

export type InteractionSourceModule = keyof typeof SOURCE_MODULE_TARGETS;

export type InteractionTargetRef = {
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
};

export type PartnerCapabilityView = {
  granteeId: string;
  canReact: boolean;
  canComment: boolean;
  grantRole: string | null;
  hasExplicitCapability: boolean;
  version: number;
};

export type TargetPolicyView = {
  allowedView: boolean;
  viewerAccountId?: string;
  sourceModule?: InteractionSourceModule;
  targetType?: string;
  targetId?: string;
  safeLabel?: string;
  targetState?: string;
  linkHref?: string | null;
  mode?: InteractionMode;
  modeVersion?: number;
  sourceCanReact?: boolean;
  sourceCanComment?: boolean;
  canReact?: boolean;
  canComment?: boolean;
  canManageSettings?: boolean;
  grantRole?: string | null;
  hasExplicitCapability?: boolean;
  spaceActive?: boolean;
  partnerCapability?: PartnerCapabilityView | null;
};

export type ReactionActorEntry = {
  actorId: string;
  reactionType: ReactionTypeId;
  updatedAt: string;
  isSelf: boolean;
};

export type ReactionSummary = {
  counts: Record<ReactionTypeId, number>;
  total: number;
  myReaction: ReactionTypeId | null;
  actors: ReactionActorEntry[];
};

export type CommentItem = {
  id: string;
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  rootId: string;
  replyToCommentId: string | null;
  authorId: string;
  authorLabel: string;
  isSelf: boolean;
  body: string | null;
  state: "active" | "deleted" | "purged";
  isTombstone: boolean;
  tombstoneLabel: string | null;
  isEdited: boolean;
  version: number;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
  replyToAuthorLabel: string | null;
  mentions: string[];
  replies?: CommentItem[];
};

export type PanelPayload = {
  policy: TargetPolicyView;
  reactions: ReactionSummary | null;
  comments?: CommentItem[];
  nextCursor?: { createdAt: string; id: string } | null;
};

export type MentionCandidate = {
  accountId: string;
  displayName: string;
};

export type ActivityFeedItem = {
  id: string;
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  safeLabel: string;
  linkHref: string;
  actorId: string;
  actorLabel: string;
  isSelf: boolean;
  eventType: string;
  commentId: string | null;
  reactionType: ReactionTypeId | null;
  snippet: string | null;
  occurredAt: string;
};

export type ActivityFeedPayload = {
  items: ActivityFeedItem[];
  nextCursor: { occurredAt: string; id: string } | null;
};

export type SearchCommentItem = {
  id: string;
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  safeLabel: string;
  linkHref: string;
  authorId: string;
  authorLabel: string;
  snippet: string;
  isEdited: boolean;
  createdAt: string;
};

export type SearchCommentsPayload = {
  items: SearchCommentItem[];
  total: number;
  facets: Record<string, number>;
  nextCursor: { createdAt: string; id: string } | null;
};

export type HistoryEventItem = {
  id: string;
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  safeLabel: string;
  entityId: string | null;
  actorLabel: string;
  action: string;
  previousVersion: number | null;
  currentVersion: number | null;
  occurredAt: string;
};

export type CommentRevisionItem = {
  revision: number;
  body: string;
  createdAt: string;
};

export type HistoryPayload = {
  events: HistoryEventItem[];
  revisions: CommentRevisionItem[];
};

export type TrashCommentItem = {
  trashId: string;
  commentId: string;
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  safeLabel: string;
  canRestore: boolean;
  trashedAt: string;
  expiresAt: string;
};

export type ExportJobItem = {
  id: string;
  state: string;
  manifest: { commentCount: number; reactionCount: number };
  createdAt: string;
};

export type BackupSnapshotItem = {
  id: string;
  contentHash: string;
  commentCount: number;
  reactionCount: number;
  settingCount: number;
  createdAt: string;
};

export type ResolvedNotificationLink =
  | { available: false }
  | {
      available: true;
      href: string;
      safeLabel: string;
      sourceModule: InteractionSourceModule;
      targetType: string;
      targetId: string;
      commentId: string | null;
      category: string;
    };
