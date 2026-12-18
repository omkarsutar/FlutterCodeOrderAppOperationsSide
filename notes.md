E:\Flutter Projects after 10Oct2025\OrderZAppOperationsSide\testing01 branch\testing01BranchOrderAppOperationsSide\backupSchemasOfsupaDbOrderApp01On18Dec2026 here is the latest supabase schema for your reference.  On Users page if role of user is retailer and "Retailer Shop Link" is available for the user then on the tile also show his shop name with a button after clicking it will navigate to "View Shop" page like it is working on purchase order tile just after opening provide back button such that it will navigate back to this Users page. And on "Retailer Shop Links" page provide same icons/buttons to open the "View Shop" page. and for user provide icon if clicked it should open Users page where it should scroll to and focus the tile of the user and can navigate back to this  "Retailer Shop Links" page. do this without breaking current working.





ok i built and run the retailer app. when app and screen was closed on getting notification the notification appeared in tray but no count displayed on app icon. 

when i was already in the app and notification got in notification tray, then inside app notification bell count was not appeared and in notification page also it did not appear. but when i pulled down to refresh the page data the notification page got the new notification. but by pulling and refreshing data on any page bell count did not appeared. the bell count appeared only when i closed and reopend the app.


then when i clicked the bell count it navigated to notifications page then i clicked the new notification tile. on tapping the tile the notification grayed out as expected. the bell count get vanished but from the notification tray of the mobile screen the notification did not disappeared.

also after tapping the notification tile from notification page if the notification type is "Delivery remainder" then it should navigate to products page to add items to cart.

how to solve these errors and on which tables should i enable realtime in supabase.