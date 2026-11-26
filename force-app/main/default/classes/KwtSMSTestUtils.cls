/*
 * FILE:      classes/KwtSMSTestUtils.cls
 * CREATED:   2026-11-26 15:10 +03
 * TASK:      Job 132
 * WHAT:      Test helper that assigns the KwtSMS_Admin permission set to the running test user
 * WHY:       Apex code uses WITH SECURITY_ENFORCED; the test user (a System Administrator) has no
 *            field-level access to the custom fields until the permission set is assigned. The
 *            assignment lives only inside the test transaction and is rolled back.
 */
@IsTest
public class KwtSMSTestUtils {
    public static void grantAdminAccess() {
        Id uid = UserInfo.getUserId();
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet WHERE Name = 'KwtSMS_Admin' LIMIT 1];
        if (ps.isEmpty()) return;
        Integer existing = [SELECT COUNT() FROM PermissionSetAssignment
                            WHERE AssigneeId = :uid AND PermissionSetId = :ps[0].Id];
        if (existing > 0) return;
        // runAs avoids MIXED_DML_OPERATION when the caller has already done non-setup DML
        System.runAs(new User(Id = uid)) {
            insert new PermissionSetAssignment(AssigneeId = uid, PermissionSetId = ps[0].Id);
        }
    }
}
