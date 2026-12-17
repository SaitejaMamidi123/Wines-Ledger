public without sharing class KhataNotificationService {
    @TestVisible
    private static Set<String> otherStaffRecipientIds() {
        Set<String> recipientIds = new Set<String>();
        for (PermissionSetAssignment assignment : [
            SELECT AssigneeId
            FROM PermissionSetAssignment
            WHERE PermissionSet.Name = 'Village_Shop_Khata_Staff'
                AND Assignee.IsActive = true
                AND AssigneeId != :UserInfo.getUserId()
        ]) {
            recipientIds.add(String.valueOf(assignment.AssigneeId));
        }
        return recipientIds;
    }

    public static void notifyOtherStaff(String title, String body, Id targetId) {
        Set<String> recipientIds = otherStaffRecipientIds();
        if (recipientIds.isEmpty()) {
            return;
        }

        List<CustomNotificationType> notificationTypes = [
            SELECT Id
            FROM CustomNotificationType
            WHERE DeveloperName = 'Khata_Staff_Activity'
            LIMIT 1
        ];
        if (notificationTypes.isEmpty()) {
            throw new AuraHandledException(
                'Staff notifications are not configured. Deploy the Khata notification type and try again.'
            );
        }

        Messaging.CustomNotification notification = new Messaging.CustomNotification();
        notification.setNotificationTypeId(String.valueOf(notificationTypes[0].Id));
        notification.setTitle(title.length() > 120 ? title.substring(0, 120) : title);
        notification.setBody(body);
        notification.setTargetId(String.valueOf(targetId));
        notification.send(recipientIds);
    }
}
