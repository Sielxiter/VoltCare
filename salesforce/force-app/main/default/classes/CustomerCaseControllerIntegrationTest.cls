/** Runs as portal users created in the test, so sharing and permissions are real. */
@IsTest
private class CustomerCaseControllerIntegrationTest {
    @IsTest static void customerSeesOnlyOwnContactCases() {
        User customer = VoltCareTestData.customer();
        User otherCustomer = VoltCareTestData.customer();
        Case ownCase = new Case(Subject='Portal ownership test', ContactId=customer.ContactId, Status='New', Origin='Web');
        Case otherCase = new Case(Subject='Other customer private case', ContactId=otherCustomer.ContactId, Status='New', Origin='Web');
        insert new List<Case>{ownCase, otherCase};
        System.runAs(customer) {
            Set<Id> ids = new Set<Id>();
            for (Case item : CustomerCaseController.getMyCases()) ids.add(item.Id);
            System.assert(ids.contains(ownCase.Id), 'Own contact case should be visible');
            System.assert(!ids.contains(otherCase.Id), 'Another contact case must not be returned');
        }
    }
    @IsTest static void customerCanReportAProblemAndSeeIt() {
        User customer = VoltCareTestData.customer();
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        String caseNumber;
        System.runAs(customer) {
            caseNumber = CustomerCaseController.createCase('Cable damaged', 'The cable is torn.', borne.Id);
            Set<String> numbers = new Set<String>();
            for (Case item : CustomerCaseController.getMyCases()) numbers.add(item.CaseNumber);
            System.assert(numbers.contains(caseNumber), 'The reported case should be listed');
        }
        Case created = [SELECT ContactId, AccountId, Borne__c, Origin FROM Case WHERE CaseNumber = :caseNumber];
        System.assertEquals(customer.ContactId, created.ContactId);
        System.assertEquals(customer.Contact.AccountId, created.AccountId);
        System.assertEquals(borne.Id, created.Borne__c);
        System.assertEquals('Web', created.Origin);
    }
    @IsTest static void technicianCannotUseCustomerCases() {
        User technician = VoltCareTestData.technician();
        System.runAs(technician) {
            Boolean denied = false;
            try { CustomerCaseController.getMyCases(); }
            catch (AuraHandledException ex) { denied = true; }
            System.assert(denied, 'Technician-only access must be rejected');
        }
    }
}
