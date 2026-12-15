**B2B:
Primary Users (Business Firms):**

Internal Users (CA Firm)


**Super Admin**

The Super Admin is typically the Firm Owner, Senior Partner, or Authorized Head of the CA Firm.

**Responsibilities:** 

1. Subscription Management
2. Firm ConfigurationUser Management
3. Role Management
4. Permission Control
5. Monitoring Operations
6. Activity Tracking
7. Performance Reporting

**Super Admin Dashboard profile;**

1. **Home:** 

   1. Quick Actions
   2. Quick Summary details of client works and Alerts
   3. Calendar and Task details and pending works 
2. **Client management**

   1. Overall Client cards(Clickable) with minimal details
   2. After client selection it should show every details(Company, GST, TDS, Audit), Present who was filling and who was monitoring the filling(CA Admin), Any action buttons and card which shows recent logs of that client
   3. Client creation with minimal details of client entry and assigning it to the CA admin(Users) to proceed further to fill the every company/firm details
3. **User Management:** User add, delete, modify and permissions restrictions with page enabling(Portal screens customization of CA Admins) of their portal 
4. **Communication:** It is a chat tab to communicate may be text, file or any doc
5. **Super Admin may or may not be as it depends on the firm as some will be big MNCs some will be mid level startups and some will be initial startup where founder will super admin and admin:**

   1. Perform GST Filing
   2. Process TDS
   3. Conduct Audits
   4. Handle Client Work



**Admin (Qualified CA)**

The Admin is the operational head responsible for managing clients and overseeing compliance activities.

**Responsibilities**

1. **Client Management:**

   1. May or may not be create Clients
   2. Manage Client Profiles
   3. Assign Clients to CA articleship students for GST or TDS or Audit or all of them
   4. Client GST/TDS/Audit filling or review and submitting the audit
2. **Task Management:**

   1. Assign tasks(client audits, GST, TDS) to Articles
   2. Allocate Tasks
   3. Review Work
   4. Monitor Progress
   5. Compliance Management
   6. GST Review
   7. TDS Review
   8. Audit Review
   9. Deadline Monitoring
3. **Communication Management**

   1. Client Communication
   2. Internal Team Communication
   3. Document Requests
   4. Follow-Ups
   5. Calendar \& Alerts
   6. GST Deadlines
   7. TDS Deadlines
   8. Audit Deadlines
   9. Client Follow-Ups
4. **User Management**

   1. Create and Modify user profiles strictly no delete option for the admin

**Admin (Qualified CA) profile Dashboard:**

   1. **Home**

      1. Quick Actions
      2. Calendar with his tasks showing
      3. Deadlines and quick alerts tab(Showing alerts of his tasks and related to works assigned to articleship) 
   2. **Client management**

      1. Client Form fill up after the client creation from the super admin
      2. After client selection it should show every details(Company, GST, TDS, Audit), Present who was filling with action buttons and card which shows recent logs of that client
   3. **Task management**

      1. Assigning task to the articleship/users for filling 
      2. While assigning the tasks need to raise the required docs from the client so the user can raise and get the required docs from the client.
      3. Task related alerts
   4. **Communication**

      1. It is a chat tab to communicate may be text, file or any doc.
      2. The communication should an advanced chat application, It should be internal company chat and if any whatsapp chat like if we message here it should be sent through whatsapp api to the clients etc.,
   5. **GST filling**

      1. GST R1
      2. GST 2B
      3. GST 3B
      4. GST 9
      5. GST 9C
   6. **TDS**

      1. 24Q
      2. 26Q
   7. **Audit**

      1. Statutory Audit
      2. Tax Audit
   8. **Profile and User Management**


**Users (Articleship / CA Interns):**

Articles are execution-level users who perform operational work assigned by Admins.

**Responsibilities**

1. Client Coordination
2. Contact Clients
3. Collect Financial Data
4. Collect Documents
5. Follow-Up for Missing Information
6. Compliance Processing
7. GST Processing and reconciliation 
8. TDS Processing and reconciliation 
9. Audit Execution
10. Data Entry
11. Task Execution
12. Complete Assigned Tasks
13. Upload Documents
14. Update Progress
15. Submit Work for Review

**Users (Articles / CA Interns) profile dashboard:**

1. **Home**

   1. Quick Actions
   2. Calendar with his tasks showing
   3. Alerts on deadlines meeting of submission
2. **Task tracking**

   1. Task related information and management
   2. Tasks prioritizing Management
   3. Documents gathering checklist and prioritizing them according to deadlines
3. **Communication**

   1. It is a chat tab to communicate may be text, file or any doc.
   2. The communication should an advanced chat application, It should be internal company chat and if any whatsapp chat like if we message here it should be sent through whatsapp api to the clients etc.,
4. **GST**

   1. Dropdown selection of clients according to the assigned clients work

      1. GST R1
      2. GST 2B
      3. GST 3B
      4. GST 9
      5. GST 9C
5. **TDS**

   1. Dropdown selection of clients according to the assigned clients work

      1. 24Q
      2. 26Q
6. **Audit**

   1. Dropdown selection of clients according to the assigned clients work

      1. Statutory Audit
      2. Tax Audit
7. **Profile Management**



User Architecture:

Super Admin --> Admins (Qualified CAs) --> Users / Articles



Note: Based on Firm, admin(Qualified CA) and Users (Articles / CA Interns) their responsibilities of work and access of task management, client management , user management  i mean some Firm have three admin so in that one admin do client management , task management and another admin can do user management .. so based on they can only access that type of responsibilities other or not these user management and so here need RBAC + User-Specific Permissions (Overrides).



**B2C:**

**Primary Users (Business Firms):**

External Users

**Modules:**

Only GST and TDS filling

Based on the Subscription firms count restriction
**Admin (Qualified CA)**

The Admin is the operational head responsible for managing clients and overseeing compliance activities.

**User profile Dashboard:**

1. **Home**

   1. Quick Actions
   2. Calendar with his tasks showing
   3. Deadlines and quick alerts tab
2. **Firm Management**

   1. Firm add on according to the subscription plan
   2. Firm selection it should show every details(Company, GST, TDS, Audit), Present who was filling with action buttons and card which shows recent logs of that client
3. **Task management**

   1. Assigning task to the articleship/users for filling
   2. While assigning the tasks need to raise the required docs from the client so the user can raise and get the required docs from the client.
   3. Task related alerts
4. **Communication**

   1. It is a chat tab to communicate may be text, file or any doc.
   2. The communication should an advanced chat application, It should be internal company chat and if any whatsapp chat like if we message here it should be sent through whatsapp api to the clients etc.,
5. **GST filling**

   1. GST R1
   2. GST 2B
   3. GST 3B
   4. GST 9
   5. GST 9C
6. **TDS**

   1. 24Q
   2. 26Q
7. **Audit**

   1. Statutory Audit
   2. Tax Audit
8. **Profile Management**

