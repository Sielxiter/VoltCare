User technicianUser = [
    SELECT Id
    FROM User
    WHERE Contact.External_Id__c = 'T001'
    LIMIT 1
];

System.resetPassword(technicianUser.Id, true);
System.debug('Password-reset email sent for the Test Technician portal user.');
