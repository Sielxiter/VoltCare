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

    @IsTest static void reportedProblemGoesToATechnicianOfTheStationSector() {
        Account account = new Account(Name = 'Test Customer Account');
        insert account;
        Contact customer = new Contact(LastName = 'Test Customer', AccountId = account.Id, Contact_Type__c = 'Customer');
        Contact north = new Contact(LastName = 'North Tech', AccountId = account.Id, Contact_Type__c = 'Technician', Sector__c = 'North');
        Contact south = new Contact(LastName = 'South Tech', AccountId = account.Id, Contact_Type__c = 'Technician', Sector__c = 'South');
        insert new List<Contact>{ customer, north, south };
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        update as system new Station__c(Id = borne.Station__c, Routing_Sector__c = 'North');
        CustomerCaseController.permissionBypassForTest = true;
        CustomerCaseController.contactOverrideForTest = customer.Id;

        String caseNumber = CustomerCaseController.createCase('Screen broken', 'The screen is black.', borne.Id);

        Case created = [SELECT Assigned_Technician__c FROM Case WHERE CaseNumber = :caseNumber WITH SYSTEM_MODE];
        System.assertEquals(north.Id, created.Assigned_Technician__c);
    }

    @IsTest static void reportWithoutChargingPointStillGetsATechnician() {
        Account account = new Account(Name = 'Test Customer Account');
        insert account;
        Contact customer = new Contact(LastName = 'Test Customer', AccountId = account.Id, Contact_Type__c = 'Customer');
        Contact technician = new Contact(LastName = 'Any Tech', AccountId = account.Id, Contact_Type__c = 'Technician', Sector__c = 'East');
        insert new List<Contact>{ customer, technician };
        CustomerCaseController.permissionBypassForTest = true;
        CustomerCaseController.contactOverrideForTest = customer.Id;

        String caseNumber = CustomerCaseController.createCase('App problem', 'I cannot see my session.', null);

        Case created = [SELECT Assigned_Technician__c FROM Case WHERE CaseNumber = :caseNumber WITH SYSTEM_MODE];
        System.assertEquals(technician.Id, created.Assigned_Technician__c);
    }
}
