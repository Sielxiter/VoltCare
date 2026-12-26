@IsTest
private class BorneStatusTriggerTest {
    @IsTest static void statusChangeWithoutTimestampIsStamped() {
        Borne__c borne = VoltCareTestData.chargingPoint('Hors service');
        Datetime faultTime = Datetime.newInstanceGMT(2026, 12, 1, 8, 0, 0);
        borne.Last_Status_Timestamp__c = faultTime;
        update borne;

        Datetime before = System.now().addSeconds(-1);
        update new Borne__c(Id = borne.Id, Status__c = 'Disponible'); // e.g. the repair flow
        Datetime stamped = [SELECT Last_Status_Timestamp__c FROM Borne__c WHERE Id = :borne.Id].Last_Status_Timestamp__c;
        System.assert(stamped >= before, 'A status change must record when it happened');
    }

    @IsTest static void timestampGivenWithTheStatusIsKept() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        Datetime chargerTime = Datetime.newInstanceGMT(2026, 12, 1, 9, 0, 0);
        update new Borne__c(Id = borne.Id, Status__c = 'En charge', Last_Status_Timestamp__c = chargerTime);
        System.assertEquals(chargerTime, [SELECT Last_Status_Timestamp__c FROM Borne__c WHERE Id = :borne.Id].Last_Status_Timestamp__c);
    }

    @IsTest static void otherChangesLeaveTheTimestampAlone() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        Datetime original = [SELECT Last_Status_Timestamp__c FROM Borne__c WHERE Id = :borne.Id].Last_Status_Timestamp__c;
        update new Borne__c(Id = borne.Id, Name = 'Renamed point');
        System.assertEquals(original, [SELECT Last_Status_Timestamp__c FROM Borne__c WHERE Id = :borne.Id].Last_Status_Timestamp__c);
    }
}
