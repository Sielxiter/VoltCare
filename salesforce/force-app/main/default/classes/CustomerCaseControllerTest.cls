@IsTest
private class CustomerCaseControllerTest {
    @IsTest static void reportedProblemIsLinkedToTheCustomer() {
        Account account = new Account(Name = 'Test Customer Account');
        insert account;
        Contact customer = new Contact(LastName = 'Test Customer', AccountId = account.Id);
        insert customer;
        CustomerCaseController.permissionBypassForTest = true;
        CustomerCaseController.contactOverrideForTest = customer.Id;

        String caseNumber = CustomerCaseController.createCase('Cable damaged', 'The cable is torn.', null);

        Case created = [SELECT ContactId, AccountId, Status, Origin, Maintenance_Type__c FROM Case WHERE CaseNumber = :caseNumber];
        System.assertEquals(customer.Id, created.ContactId);
        System.assertEquals(account.Id, created.AccountId);
        System.assertEquals('New', created.Status);
        System.assertEquals('Web', created.Origin);
        System.assertEquals(null, created.Maintenance_Type__c);
    }

    @IsTest static void blankSubjectIsRejected() {
        CustomerCaseController.permissionBypassForTest = true;
        try {
            CustomerCaseController.createCase(' ', 'Description', null);
            System.assert(false, 'A blank subject should be rejected');
        } catch (AuraHandledException expected) {
            System.assertNotEquals(null, expected);
        }
    }
}
