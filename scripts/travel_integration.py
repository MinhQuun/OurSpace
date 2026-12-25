from integration_cases.travel_planner_trips import TravelPlannerTripsCases
from integration_cases.travel_planner_itinerary import TravelPlannerItineraryCases
from integration_cases.travel_planner_services import TravelServicesCases
from integration_cases.travel_planner_preparation import TravelPreparationCases
from integration_cases.travel_planner_links import TravelLinksCases
from integration_cases.travel_planner_memories import TravelMemoriesCases
from integration_cases.travel_planner_recovery import TravelRecoveryCases


class TravelIntegrationTests(
    TravelRecoveryCases,
    TravelPlannerTripsCases,
    TravelPlannerItineraryCases,
    TravelServicesCases,
    TravelPreparationCases,
    TravelLinksCases,
    TravelMemoriesCases,
):
    pass
