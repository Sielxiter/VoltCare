/** Runs as portal users created in the test, so permissions are really exercised. */
@IsTest
private class TechnicianCaseControllerIntegrationTest {
    @IsTest
    static void technicianSeesAndClosesAssignedCase() {
        User technician = VoltCareTestData.technician();
        Case assignedCase = new Case(Subject = 'Assigned repair', Status = 'New', Assigned_Technician__c = technician.ContactId);
        insert assignedCase;

        System.runAs(technician) {
            List<TechnicianCaseController.CaseSummary> cases = TechnicianCaseController.getMyCases();
            System.assertEquals(1, cases.size());
            System.assertEquals(assignedCase.Id, cases[0].id);
            Test.startTest();
            TechnicianCaseController.updateMyCaseStatus(assignedCase.Id, 'Closed');
            Test.stopTest();
        }
        System.assertEquals('Closed', [SELECT Status FROM Case WHERE Id = :assignedCase.Id].Status);
    }

    @IsTest
    static void technicianCannotChangeSomeoneElsesCase() {
        User technician = VoltCareTestData.technician();
        User otherTechnician = VoltCareTestData.technician();
        Case otherCase = new Case(Subject = 'Other repair', Status = 'New', Assigned_Technician__c = otherTechnician.ContactId);
        insert otherCase;

        System.runAs(technician) {
            System.assertEquals(0, TechnicianCaseController.getMyCases().size());
            Boolean denied = false;
            try {
                TechnicianCaseController.updateMyCaseStatus(otherCase.Id, 'Closed');
            } catch (AuraHandledException expected) {
                denied = true;
            }
            System.assert(denied, 'A technician must not change a Case assigned to someone else');
        }
        System.assertEquals('New', [SELECT Status FROM Case WHERE Id = :otherCase.Id].Status);
    }

    @IsTest
    static void customerCannotUseTechnicianCases() {
        User customer = VoltCareTestData.customer();
        System.runAs(customer) {
            Boolean denied = false;
            try {
                TechnicianCaseController.getMyCases();
            } catch (AuraHandledException expected) {
                denied = true;
            }
            System.assert(denied, 'Customer access must be rejected');
        }
    }
}
