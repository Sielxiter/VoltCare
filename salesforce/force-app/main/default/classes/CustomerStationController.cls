/**
 * Read-only station explorer for customer Experience Cloud pages.
 * External org-wide defaults are Private, and recent API versions run queries in
 * user mode by default, so public network data is read in SYSTEM_MODE after the
 * custom permission check.
 */
public without sharing class CustomerStationController {
    public class ChargingPointSummary {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String name { get; set; }
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public Decimal power { get; set; }
    }

    public class StationSummary {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String name { get; set; }
        @AuraEnabled public String city { get; set; }
        @AuraEnabled public String address { get; set; }
        @AuraEnabled public Integer totalPoints { get; set; }
        @AuraEnabled public Integer availablePoints { get; set; }
        @AuraEnabled public List<ChargingPointSummary> chargingPoints { get; set; }
    }

    @AuraEnabled
    public static List<StationSummary> getStations() {
        if (!FeatureManagement.checkPermission('VoltCare_Customer_Portal')) {
            throw new AuraHandledException('Customer portal access is required.');
        }
        List<StationSummary> result = new List<StationSummary>();
        for (Station__c station : [
            SELECT Id, Name, City__c, Address__c,
                   (SELECT Id, Name, Status__c, Power__c FROM Bornes__r ORDER BY Name)
            FROM Station__c
            WITH SYSTEM_MODE
            ORDER BY Name
        ]) {
            StationSummary summary = new StationSummary();
            summary.id = station.Id;
            summary.name = station.Name;
            summary.city = station.City__c;
            summary.address = station.Address__c;
            summary.totalPoints = station.Bornes__r.size();
            summary.availablePoints = 0;
            summary.chargingPoints = new List<ChargingPointSummary>();
            for (Borne__c point : station.Bornes__r) {
                ChargingPointSummary pointSummary = new ChargingPointSummary();
                pointSummary.id = point.Id;
                pointSummary.name = point.Name;
                pointSummary.status = point.Status__c;
                pointSummary.power = point.Power__c;
                summary.chargingPoints.add(pointSummary);
                if (point.Status__c == 'Disponible') {
                    summary.availablePoints++;
                }
            }
            result.add(summary);
        }
        return result;
    }
}
