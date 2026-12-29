import { MoneyService } from "@/modules/budget-savings/service.server";
import { BucketListService } from "@/modules/bucket-list/service.server";
import { PlacesService } from "@/modules/food-places/service.server";
import { TravelPlannerService } from "@/modules/travel-planner/service.server";
import { MediaService } from "@/modules/media-library/media/service.server";
import { PhotobookService } from "@/modules/photobooks/service.server";
import { CoupleCalendarService } from "@/modules/couple-calendar/service.server";
import { SpecialMomentsService } from "@/modules/special-moments/service.server";
import { CoupleInteractionService } from "@/modules/couple-interaction/service.server";
import { DiaryService } from "@/modules/photobooks/diary.service.server";
import { AlbumService } from "@/modules/media-library/albums/service.server";
import { PermissionService } from "@/modules/account-platform/permissions/service.server";
import { ProfileService } from "@/modules/account-platform/profile/service.server";
import { HomeService } from "@/modules/account-platform/home/service.server";
import { SpaceService } from "@/modules/account-platform/spaces/service.server";
import "server-only";
import { PairingService } from "@/modules/account-platform/pairing/service.server";
import { createDatabase } from "@/server/shared/database.server";
import { AuthProvider } from "@/modules/account-platform/auth/provider.server";
import { SessionService } from "@/modules/account-platform/auth/session.server";
import { MfaService } from "@/modules/account-platform/auth/mfa.server";

import { RecoveryService } from "@/modules/account-platform/auth/recovery.server";
import { SecurityActivityService } from "@/modules/account-platform/auth/security-activity.server";
import { NotificationService } from "@/modules/account-platform/notifications/service.server";
import { TrashService } from "@/modules/account-platform/trash/service.server";
import { ExportService } from "@/modules/account-platform/export/service.server";
import { BackupService } from "@/modules/account-platform/backup/service.server";
import { StorageOverviewService } from "@/modules/account-platform/storage/service.server";
import { AccountLifecycleService } from "@/modules/account-platform/lifecycle/service.server";

let instance:
  | {
      origin: string;
      secure: boolean;
      provider: AuthProvider;
      sessions: SessionService;
      mfa: MfaService;
      recovery: RecoveryService;
      security: SecurityActivityService;
      pairing: PairingService;
      spaces: SpaceService;
      permissions: PermissionService;
      profile: ProfileService;
      home: HomeService;
      notifications: NotificationService;
      trash: TrashService;
      export: ExportService;
      backup: BackupService;
      storageOverview: StorageOverviewService;
      accountLifecycle: AccountLifecycleService;
      media: MediaService;
      album: AlbumService;
      photobook: PhotobookService;
      diary: DiaryService;
      places: PlacesService;
      money: MoneyService;
      bucketList: BucketListService;
      trips: TravelPlannerService;
      calendar: CoupleCalendarService;
      specialMoments: SpecialMomentsService;
      coupleInteraction: CoupleInteractionService;
    }
  | undefined;
export function authRuntime() {
  if (instance) return instance;
  const origin = new URL(process.env.APP_ORIGIN ?? "");
  if (
    origin.origin !== process.env.APP_ORIGIN ||
    origin.username ||
    origin.password ||
    (origin.protocol !== "https:" &&
      !(
        origin.protocol === "http:" &&
        ["localhost", "127.0.0.1"].includes(origin.hostname)
      ))
  ) {
    throw new Error("Auth configuration unavailable");
  }
  const provider = new AuthProvider(
    process.env.SUPABASE_AUTH_URL ?? "",
    process.env.SUPABASE_PUBLISHABLE_KEY,
  );
  const db = createDatabase(process.env.DATABASE_URL ?? "");
  instance = {
    origin: origin.origin,
    secure: origin.protocol === "https:",
    provider,
    sessions: new SessionService(db, provider),
    mfa: new MfaService(db, provider),
    recovery: new RecoveryService(db, provider),
    security: new SecurityActivityService(db),
    pairing: new PairingService(db),
    spaces: new SpaceService(db, provider),
    permissions: new PermissionService(db),
    profile: new ProfileService(db),
    home: new HomeService(db),
    notifications: new NotificationService(db),
    trash: new TrashService(db),
    export: new ExportService(db),
    backup: new BackupService(db),
    storageOverview: new StorageOverviewService(db),
    accountLifecycle: new AccountLifecycleService(db, provider),
    media: new MediaService(db),
    album: new AlbumService(db),
    photobook: new PhotobookService(db),
    diary: new DiaryService(db),
    places: new PlacesService(db),
    money: new MoneyService(db),
    bucketList: new BucketListService(db),
    trips: new TravelPlannerService(db),
    calendar: new CoupleCalendarService(db),
    specialMoments: new SpecialMomentsService(db),
    coupleInteraction: new CoupleInteractionService(db),
  };
  return instance;
}
