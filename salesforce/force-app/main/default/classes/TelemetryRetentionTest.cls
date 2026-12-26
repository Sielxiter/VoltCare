@IsTest
private class TelemetryRetentionTest {
    private static Borne__c point() {
        return VoltCareTestData.chargingPoint('Disponible');
    }

    private static List<Mesure_Borne__c> measurements(Id borneId, Integer count, Datetime createdAt) {
        List<Mesure_Borne__c> records = new List<Mesure_Borne__c>();
        for (Integer i = 0; i < count; i++) {
            records.add(new Mesure_Borne__c(
                External_Id__c = 'RET-' + VoltCareTestData.uniqueKey(), Borne__c = borneId,
                Temperature__c = 30, Voltage__c = 230, Current__c = 10, Timestamp__c = createdAt
            ));
        }
        insert records;
        for (Mesure_Borne__c record : records) {
            Test.setCreatedDate(record.Id, createdAt);
        }
        return records;
    }

    @IsTest static void deletesRecordsOlderThanTheRetentionPeriod() {
        Borne__c borne = point();
        measurements(borne.Id, 3, Datetime.now().addHours(-2));
        List<Mesure_Borne__c> recent = measurements(borne.Id, 2, Datetime.now().addMinutes(-5));
        insert new Processed_Event__c(Message_Id__c = 'old-event', Borne__c = borne.Id, Event_Type__c = 'TELEMETRY');
        Test.setCreatedDate([SELECT Id FROM Processed_Event__c LIMIT 1].Id, Datetime.now().addHours(-3));

        TelemetryRetention.purge();

        System.assertEquals(2, [SELECT COUNT() FROM Mesure_Borne__c]);
        System.assertEquals(2, [SELECT COUNT() FROM Mesure_Borne__c WHERE Id IN :recent]);
        System.assertEquals(0, [SELECT COUNT() FROM Processed_Event__c]);
    }

    @IsTest static void keepsOnlyTheNewestRecordsWhenThereAreTooMany() {
        Borne__c borne = point();
        measurements(borne.Id, 4, Datetime.now().addMinutes(-30));
        List<Mesure_Borne__c> newest = measurements(borne.Id, 3, Datetime.now().addMinutes(-1));
        TelemetryRetention.maxRecords = 3;

        TelemetryRetention.purge();

        System.assertEquals(3, [SELECT COUNT() FROM Mesure_Borne__c]);
        System.assertEquals(3, [SELECT COUNT() FROM Mesure_Borne__c WHERE Id IN :newest]);
    }
}
