@IsTest
private class BorneMaintenanceTrackerTest {
    @IsTest static void closingACaseRecordsTheMaintenance() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        Case preventive = new Case(Subject = 'High failure risk', Status = 'New', Borne__c = borne.Id, Maintenance_Type__c = 'Preventive');
        insert preventive;
        System.assertEquals(null, [SELECT Last_Maintenance__c FROM Borne__c WHERE Id = :borne.Id].Last_Maintenance__c);

        Datetime before = System.now().addSeconds(-1);
        preventive.Status = 'Closed';
        update preventive;

        Datetime recorded = [SELECT Last_Maintenance__c FROM Borne__c WHERE Id = :borne.Id].Last_Maintenance__c;
        System.assert(recorded != null && recorded >= before, 'Closing the Case must record the maintenance');
    }

    @IsTest static void otherCaseChangesRecordNothing() {
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        Case open = new Case(Subject = 'Fault', Status = 'New', Borne__c = borne.Id);
        insert open;
        open.Priority = 'High';
        update open;
        System.assertEquals(null, [SELECT Last_Maintenance__c FROM Borne__c WHERE Id = :borne.Id].Last_Maintenance__c);
    }
}
