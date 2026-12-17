/** Demo-org integration test. Test records are rolled back by Salesforce. */
@IsTest(SeeAllData=true)
private class CustomerCaseControllerIntegrationTest {
    @IsTest static void customerSeesOnlyOwnContactCases() {
        User customer = [SELECT Id, ContactId FROM User WHERE Username = 'client1.portal@voltcare-demo.example' LIMIT 1];
        Contact other = new Contact(LastName='Other routing test customer');
        insert other;
        Case ownCase = new Case(Subject='Portal ownership test', ContactId=customer.ContactId, Status='New', Origin='Web');
        Case otherCase = new Case(Subject='Other customer private case', ContactId=other.Id, Status='New', Origin='Web');
        insert new List<Case>{ownCase, otherCase};
        System.runAs(customer) {
            List<Case> cases = CustomerCaseController.getMyCases();
            Set<Id> ids = new Set<Id>();
            for (Case item : cases) ids.add(item.Id);
            System.assert(ids.contains(ownCase.Id), 'Own contact case should be visible');
            System.assert(!ids.contains(otherCase.Id), 'Another contact case must not be returned');
        }
    }
    @IsTest static void customerCanReportAProblemAndSeeIt() {
        User customer = [SELECT Id FROM User WHERE Username = 'client1.portal@voltcare-demo.example' LIMIT 1];
        System.runAs(customer) {
            String caseNumber = CustomerCaseController.createCase('Cable damaged', 'The cable is torn.', null);
            Set<String> numbers = new Set<String>();
            for (Case item : CustomerCaseController.getMyCases()) numbers.add(item.CaseNumber);
            System.assert(numbers.contains(caseNumber), 'The reported case should be listed');
        }
    }
    @IsTest static void technicianCannotUseCustomerCases() {
        User technician = [SELECT Id FROM User WHERE Contact.External_Id__c = 'T001' AND IsActive = true LIMIT 1];
        System.runAs(technician) {
            Boolean denied = false;
            try { CustomerCaseController.getMyCases(); }
            catch (AuraHandledException ex) { denied = true; }
            System.assert(denied, 'Technician-only access must be rejected');
        }
    }
}
