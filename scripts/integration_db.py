import unittest

from integration_cases.db_common import DatabaseCase
from integration_cases.account_platform import AccountPlatformCases
from integration_cases.calendar_events import CalendarEventsCases
from integration_cases.calendar_scheduling import CalendarSchedulingCases
from integration_cases.calendar_sources import CalendarSourcesCases
from integration_cases.media_exports import MediaExportsCases
from integration_cases.media_items import MediaItemsCases
from integration_cases.media_uploads import MediaUploadsCases
from integration_cases.media_library_albums import MediaLibraryAlbumsCases
from integration_cases.photobooks_collaboration import PhotobooksCollaborationCases
from integration_cases.photobooks_library import PhotobooksLibraryCases
from integration_cases.photobooks_pages import PhotobooksPagesCases
from integration_cases.photobooks_publication import PhotobooksPublicationCases
from integration_cases.photobooks_canvas import PhotobooksCanvasCases
from integration_cases.photobooks_diary import PhotobooksDiaryCases
from integration_cases.platform import PlatformCases
from places_integration import PlacesIntegrationTests
from travel_integration import TravelIntegrationTests
from integration_cases.bucket_list import BucketListTests
from integration_cases.budget_savings import BudgetSavingsTests
from integration_cases.budget_savings_recovery import MoneyRecoveryTests
from integration_cases.m10_lifecycle import M10LifecycleTests
from integration_cases.m10_security_pairing import M10SecurityPairingTests
from integration_cases.m10_privacy_inspector import M10PrivacyInspectorTests
from integration_cases.m10_profile_home import M10ProfileHomeTests
from integration_cases.m10_notifications import M10NotificationsTests
from integration_cases.m10_storage_export_backup import M10StorageExportBackupTests
from integration_cases.m10_account_lifecycle import M10AccountLifecycleTests
from integration_cases.m10_contracts_ct01_ct08 import M10CrossModuleContractsTests


class MigrationIntegrationTests(
    AccountPlatformCases,
    CalendarEventsCases,
    CalendarSchedulingCases,
    CalendarSourcesCases,
    MediaExportsCases,
    MediaItemsCases,
    MediaUploadsCases,
    MediaLibraryAlbumsCases,
    PhotobooksCollaborationCases,
    PhotobooksLibraryCases,
    PhotobooksPagesCases,
    PhotobooksPublicationCases,
    PhotobooksCanvasCases,
    PhotobooksDiaryCases,
    PlatformCases,
    DatabaseCase,
):
    pass


if __name__ == '__main__':
    unittest.main(verbosity=2)
