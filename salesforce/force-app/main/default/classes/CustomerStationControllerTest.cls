@IsTest
private class CustomerStationControllerTest {
    @IsTest static void customerCanReadNetworkStations() {
        User customer = VoltCareTestData.customer();
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        System.runAs(customer) {
            CustomerStationController.StationSummary found;
            for (CustomerStationController.StationSummary item : CustomerStationController.getStations()) {
                if (item.id == borne.Station__c) found = item;
            }
            System.assertNotEquals(null, found, 'A customer must see stations they do not own');
            System.assertEquals(1, found.availablePoints);
        }
    }
}
