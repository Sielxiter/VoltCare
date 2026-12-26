@IsTest
private class CustomerPortalAccessAssignerTest {
    private static Integer assignmentsFor(Id userId) {
        return [
            SELECT COUNT() FROM PermissionSetAssignment
            WHERE AssigneeId = :userId AND PermissionSet.Name = :CustomerPortalAccessAssigner.PERMISSION_SET
        ];
    }

    @IsTest static void newCustomerGetsPortalAccess() {
        User customer = VoltCareTestData.newPortalUser(null); // self-registered: no Contact Type yet
        Test.startTest();
        insert customer;
        Test.stopTest();
        System.assertEquals(1, assignmentsFor(customer.Id));
    }

    @IsTest static void technicianIsNotGivenCustomerAccess() {
        User technician = VoltCareTestData.newPortalUser('Technician');
        Test.startTest();
        insert technician;
        Test.stopTest();
        System.assertEquals(0, assignmentsFor(technician.Id));
    }

    @IsTest static void existingAssignmentIsNotDuplicated() {
        User customer = VoltCareTestData.customer(); // already holds the permission set
        CustomerPortalAccessAssigner.assign(new Set<Id>{ customer.Id });
        System.assertEquals(1, assignmentsFor(customer.Id));
    }
}
