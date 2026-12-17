/**
 * Demo-org integration check for the seeded Experience Cloud technician.
 * Uses the existing portal user and Case; Salesforce rolls back test DML.
 */
@IsTest(SeeAllData=true)
private class TechnicianCaseControllerIntegrationTest {
    @IsTest
    static void technicianCanCloseAssignedCase() {
        User technician = [
            SELECT Id, ContactId
            FROM User
            WHERE Contact.External_Id__c = 'T001'
            AND IsActive = true
            LIMIT 1
        ];
        Case assignedCase = [
            SELECT Id
            FROM Case
            WHERE Assigned_Technician__c = :technician.ContactId
            AND IsClosed = false
            LIMIT 1
        ];

        System.runAs(technician) {
            Test.startTest();
            TechnicianCaseController.updateMyCaseStatus(assignedCase.Id, 'Closed');
            Test.stopTest();
            Case changedCase = [
                SELECT Status
                FROM Case
                WHERE Id = :assignedCase.Id
                WITH USER_MODE
            ];
            System.assertEquals('Closed', changedCase.Status);
        }
    }
}
