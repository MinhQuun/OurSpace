from integration_cases.travel_planner_trips import TravelPlannerTripsCases
from integration_cases.travel_planner_itinerary import TravelPlannerItineraryCases
from integration_cases.travel_planner_services import TravelServicesCases


class TravelIntegrationTests(
    TravelPlannerTripsCases,
    TravelPlannerItineraryCases,
    TravelServicesCases,
):
    pass
