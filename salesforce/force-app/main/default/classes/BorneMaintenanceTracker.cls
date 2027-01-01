/**
 * Records on the charging point when a maintenance Case on it is closed. The
 * simulator reads Last_Maintenance__c to know the point was serviced (its wear
 * goes back to zero), whether the Case was preventive or corrective.
 */
public without sharing class BorneMaintenanceTracker {
    public static void recordClosedCases(List<Case> cases, Map<Id, Case> previousById) {
        Set<Id> borneIds = new Set<Id>();
        for (Case item : cases) {
            Case previous = previousById.get(item.Id);
            if (item.IsClosed && !previous.IsClosed && item.Borne__c != null) {
                borneIds.add(item.Borne__c);
            }
        }
        if (borneIds.isEmpty()) {
            return;
        }
        List<Borne__c> updates = new List<Borne__c>();
        Datetime now = System.now();
        for (Id borneId : borneIds) {
            updates.add(new Borne__c(Id = borneId, Last_Maintenance__c = now));
        }
        update as system updates;
    }
}
