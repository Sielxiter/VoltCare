@IsTest(SeeAllData=true)
private class CustomerStationControllerTest {
    @IsTest static void customerCanReadNetworkStations() {
        User customer = [SELECT Id FROM User WHERE Username = 'client1.portal@voltcare-demo.example' LIMIT 1];
        String suffix = String.valueOf(DateTime.now().getTime());
        Station__c station = new Station__c(Name='Portal station test', External_Id__c='PORTAL-STATION-READ-' + suffix);
        insert station;
        insert new Borne__c(Name='Portal point test', External_Id__c='PORTAL-BORNE-READ-' + suffix, Station__c=station.Id, Status__c='Disponible');
        System.runAs(customer) {
            CustomerStationController.StationSummary found;
            for (CustomerStationController.StationSummary item : CustomerStationController.getStations()) {
                if (item.id == station.Id) found = item;
            }
            System.assertNotEquals(null, found, 'A customer must see stations they do not own');
            System.assertEquals(1, found.availablePoints);
        }
    }
}
