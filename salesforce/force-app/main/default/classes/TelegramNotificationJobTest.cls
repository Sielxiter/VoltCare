@IsTest
private class TelegramNotificationJobTest {
    private class Mock implements HttpCalloutMock {
        Integer code;
        String body;
        Integer calls = 0;
        String sent;
        Mock(Integer code, String body) { this.code = code; this.body = body; }
        public HttpResponse respond(HttpRequest request) {
            calls++;
            sent = request.getBody();
            HttpResponse response = new HttpResponse();
            response.setStatusCode(code);
            response.setBody(body);
            return response;
        }
    }

    private static Case assignCase(String chatId, Mock mock) {
        Contact technician = new Contact(LastName = 'Test Technician', Telegram_Chat_Id__c = chatId);
        insert technician;
        Case maintenance = new Case(Subject = 'Private customer text', Priority = 'High', Assigned_Technician__c = technician.Id);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        insert maintenance;
        Test.stopTest();
        return maintenance;
    }

    private static Notification_Log__c logFor(Case item) {
        return [SELECT Status__c, Attempt_Count__c, Telegram_Message_Id__c FROM Notification_Log__c WHERE Case__c = :item.Id];
    }

    @IsTest static void sendsOnceAndRecordsTheMessage() {
        Mock mock = new Mock(200, '{"ok":true,"result":{"message_id":42}}');
        Case item = assignCase('123456', mock);
        System.assertEquals('Sent', logFor(item).Status__c);
        System.assertEquals('42', logFor(item).Telegram_Message_Id__c);
        System.assert(!mock.sent.contains('Private customer text'), 'Case text must not leave Salesforce');

        // Running the job again must not send a second message.
        System.enqueueJob(new TelegramNotificationJob(new Set<Id>{ item.Id }));
        System.assertEquals(1, mock.calls);
    }

    @IsTest static void missingChatIdIsLoggedWithoutCallout() {
        Mock mock = new Mock(200, '{"ok":true}');
        Case item = assignCase(null, mock);
        System.assertEquals(0, mock.calls);
        System.assertEquals('Failed', logFor(item).Status__c);
        System.assertEquals(1, [SELECT COUNT() FROM Integration_Log__c WHERE Source__c = 'Telegram']);
    }

    @IsTest static void invalidTokenIsNotRetried() {
        Case item = assignCase('123456', new Mock(401, '{"ok":false}'));
        System.assertEquals('Failed', logFor(item).Status__c);
        System.assertEquals(1, logFor(item).Attempt_Count__c);
    }

    @IsTest static void rateLimitStaysPendingForRetry() {
        Case item = assignCase('123456', new Mock(429, '{"ok":false,"parameters":{"retry_after":90}}'));
        System.assertEquals('Pending', logFor(item).Status__c);
    }

    @IsTest static void serviceOutageKeepsTheCase() {
        Case item = assignCase('123456', new Mock(503, 'unavailable'));
        System.assertEquals('Pending', logFor(item).Status__c);
        System.assertEquals(1, [SELECT COUNT() FROM Case WHERE Id = :item.Id]);
    }
}
