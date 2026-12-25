import unittest

from integration_cases.places_common import PlacesCase
from integration_cases.places_catalog import PlacesCatalogCases
from integration_cases.places_plans import PlacesPlansCases
from integration_cases.places_reviews import PlacesReviewsCases
from integration_cases.places_schedules import PlacesSchedulesCases


class PlacesIntegrationTests(
    PlacesCatalogCases,
    PlacesPlansCases,
    PlacesReviewsCases,
    PlacesSchedulesCases,
    PlacesCase,
):
    pass
