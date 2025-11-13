
## User-Management-Automation-SysOps-Challenge

Project Purpose:-
This project automates the process of creating multiple users in a Linux system.Instead of adding each user manually, this Bash script reads a text file and:

## Steps:-
1. Reads each line from the input file.
2. Skips lines starting with `#` or blank lines.
3. Splits each line into:
- Username (before `;`)
- Group list (after `;`)
4. Checks if each group exists; if not, it creates it.
5. Creates a new user with a home directory `/home/username`.
6. Generates a random 12-character password.
7. Assigns the user to the required groups.
8. Saves the username and password in `/var/secure/user_passwords.txt`.
9. Logs all actions in `/var/log/user_management.log`.

## Input File Format:-

The input file contains usernames and their group memberships.

## Example: `users.txt`

## Output:
  <img width="471" height="81" alt="image" src="https://github.com/user-attachments/assets/11b44bf0-90b9-4de5-be10-1a3268b5e250" />


