/**
 * Chooses the technician for a new maintenance Case, called from the Case flows.
 *
 * Among the technicians of the station's sector who are not on leave, the one with
 * the lightest load wins: each open Case counts 1, a High priority Case counts 2.
 * On a tie, the technician who waited longest since their last Case wins, so work
 * rotates. With no technician in the sector, every available technician is a
 * candidate, so the Case is never left without one while someone can take it.
 *
 * Flows send the requests of one transaction together (for example several faults
 * at once); each choice adds to the load before the next one, to spread them.
 */
public without sharing class TechnicianAssigner {
    @TestVisible
    private static final Integer HIGH_PRIORITY_WEIGHT = 2;
    private static final String HIGH_PRIORITY = 'High';

    public class Request {
        @InvocableVariable(label='Sector' description='Routing sector of the charging station, e.g. North.')
        public String sector;

        @InvocableVariable(label='Priority' description='Priority of the new Case; High counts double in the load.')
        public String priority;
    }

    public class Result {
        @InvocableVariable(label='Technician Id' description='The chosen technician Contact, or empty if none is available.')
        public Id technicianId;
    }

    @InvocableMethod(
        label='Choose Least Busy Technician'
        description='Returns the available technician with the fewest open Cases, preferring the station sector.'
        category='VoltCare'
    )
    public static List<Result> choose(List<Request> requests) {
        List<Contact> technicians = [
            SELECT Id, Sector__c
            FROM Contact
            WHERE Contact_Type__c = 'Technician' AND On_Leave__c = false
            WITH SYSTEM_MODE
            ORDER BY CreatedDate, Id
        ];
        Map<Id, Integer> loadById = new Map<Id, Integer>();
        Map<Id, Long> lastAssignedById = new Map<Id, Long>();
        loadTechnicianState(technicians, loadById, lastAssignedById);

        List<Result> results = new List<Result>();
        Long lastChoiceAt = System.now().getTime();
        for (Request request : requests) {
            Result result = new Result();
            Contact chosen = leastBusy(candidatesFor(request, technicians), loadById, lastAssignedById);
            if (chosen != null) {
                result.technicianId = chosen.Id;
                loadById.put(chosen.Id, loadById.get(chosen.Id) + weight(request.priority));
                lastAssignedById.put(chosen.Id, ++lastChoiceAt);
            }
            results.add(result);
        }
        return results;
    }

    private static void loadTechnicianState(
        List<Contact> technicians,
        Map<Id, Integer> loadById,
        Map<Id, Long> lastAssignedById
    ) {
        for (Contact technician : technicians) {
            loadById.put(technician.Id, 0);
        }
        if (technicians.isEmpty()) {
            return;
        }
        Set<Id> technicianIds = loadById.keySet();
        for (AggregateResult row : [
            SELECT Assigned_Technician__c technician, Priority priority, COUNT(Id) total
            FROM Case
            WHERE IsClosed = false AND Assigned_Technician__c IN :technicianIds
            WITH SYSTEM_MODE
            GROUP BY Assigned_Technician__c, Priority
        ]) {
            Id technicianId = (Id) row.get('technician');
            Integer total = (Integer) row.get('total');
            loadById.put(technicianId, loadById.get(technicianId) + total * weight((String) row.get('priority')));
        }
        for (AggregateResult row : [
            SELECT Assigned_Technician__c technician, MAX(CreatedDate) lastAssigned
            FROM Case
            WHERE Assigned_Technician__c IN :technicianIds AND CreatedDate = LAST_N_DAYS:90
            WITH SYSTEM_MODE
            GROUP BY Assigned_Technician__c
        ]) {
            lastAssignedById.put((Id) row.get('technician'), ((Datetime) row.get('lastAssigned')).getTime());
        }
    }

    private static List<Contact> candidatesFor(Request request, List<Contact> technicians) {
        List<Contact> inSector = new List<Contact>();
        if (request != null && String.isNotBlank(request.sector)) {
            for (Contact technician : technicians) {
                if (request.sector.equalsIgnoreCase(technician.Sector__c)) {
                    inSector.add(technician);
                }
            }
        }
        return inSector.isEmpty() ? technicians : inSector;
    }

    private static Contact leastBusy(
        List<Contact> candidates,
        Map<Id, Integer> loadById,
        Map<Id, Long> lastAssignedById
    ) {
        Contact best;
        for (Contact candidate : candidates) {
            if (best == null || isBetter(candidate, best, loadById, lastAssignedById)) {
                best = candidate;
            }
        }
        return best;
    }

    private static Boolean isBetter(
        Contact candidate,
        Contact best,
        Map<Id, Integer> loadById,
        Map<Id, Long> lastAssignedById
    ) {
        Integer candidateLoad = loadById.get(candidate.Id);
        Integer bestLoad = loadById.get(best.Id);
        if (candidateLoad != bestLoad) {
            return candidateLoad < bestLoad;
        }
        // Never assigned counts as waiting longest.
        Long candidateLast = lastAssignedById.containsKey(candidate.Id) ? lastAssignedById.get(candidate.Id) : 0;
        Long bestLast = lastAssignedById.containsKey(best.Id) ? lastAssignedById.get(best.Id) : 0;
        return candidateLast < bestLast;
    }

    private static Integer weight(String priority) {
        return priority == HIGH_PRIORITY ? HIGH_PRIORITY_WEIGHT : 1;
    }
}
