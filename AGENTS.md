# The Council Protocol

Council is a startup and its context files are stored in different directories. The follow list states what you can find in the other directories. If you do not have access in the current workspace to the needed directories, please notify the user. Do not assume anything unless explicitly stated by the user.

- The system design with logos and guidelines
- The company information including problem, idea, technical proposal, team and other relevant details

This project requires access to both the public codebase (`council-protocol-evm`) and the private startup context (`council-startup`).

## For Claude Code Users

1. **Clone both repos as siblings (same directory level):**
   ```bash
   git clone <council-startup-url> ../council-startup
   git clone <council-protocol-evm-url> ../council-protocol-evm
   ```

2. **Create `.claude/settings.local.json` in `council-protocol-evm`:**
   ```json
   {
     "permissions": {
       "additionalDirectories": [
         "../council-startup"
       ]
     }
   }
   ```

## Project context:
- Solidity version: check the [Council.sol](/src/Council.sol) file for the pragma statement
- Context files besides the startup ones can be found in [context](/context) directory.
- Dependencies: check the remappings in [foundry.toml](/foundry.toml).
- Target chain(s): Ethereum, Sepolia, Arbitrum

## Constraints:
- Use Foundry tools only (forge, cast, anvil, chisel)
- Prefer forge-std testing utilities
- Keep functions small and focused
- Avoid unsafe patterns and unchecked external calls

## Testing requirements:
- Include unit tests and fuzz tests where applicable
- Add revert tests for all failure paths
- Use vm.assume or bound to constrain fuzz inputs

## Style:
- Use clear naming and short helper functions
- Add comments only when logic is non-obvious
- Use the clean-code-review skill for Claude (it is installed in the repository)

# Foundry Documentation
When working on anything related to Foundry (Forge, Cast, Anvil, Chisel, Solidity testing, deployment, scripting, or configuration):

1. Always consult the `foundry-docs` MCP server before implementing or modifying code.
2. Use the official Foundry documentation as the source of truth.
3. Verify CLI commands, flags, configuration options, Solidity testing APIs, cheatcodes, deployment workflows, and scripting interfaces against the documentation.
4. Prefer current Foundry documentation and APIs over outdated examples or assumptions.
5. If documentation is unavailable, explicitly state that instead of inventing information.
6. Include relevant documentation references in your explanations.
7. Follow the project's existing `foundry.toml` configuration and conventions unless explicitly instructed otherwise.


# Kleros Documentation
When working on anything related to Kleros:

1. Always consult the `kleros-docs` MCP server before implementing or modifying code.
2. Use the official Kleros documentation as the source of truth.
3. Verify contract interfaces, function signatures, events, parameters, and deployment addresses against the documentation.
4. Prefer the documentation for the protocol version V2.
5. If documentation is unavailable, explicitly state that instead of inventing information.
6. Include relevant documentation references in your explanations.

# Clean code rules

1. Replace magic literals with strongly typed enums that name the domain concept.

2. Limit functions to three parameters; package four or more into a struct for signature stability and extensibility.

3. Group distinct actions within separate code blocks, separated by blank lines.

4. Use blank lines to visually separate and structure control flow blocks.

5. Use full, descriptive variable names that clearly state their purpose, avoiding single letters and abbreviations.

6. Enforce a maximum line length by declaring intermediate variables to avoid long horizontal expressions.

7. Apply the Checks-Effects-Interactions pattern in state-changing functions to prevent reentrancy attacks.

8. Structure tests to place assertions at the end, reserving mid-process checks strictly for intermediate state verification.

9. Keep functions focused by enforcing the Single Responsibility Principle.

10. Document why code exists; let readable code explain what it does.

11. Avoid boilerplate code by creating reusable functions and following the DRY (Don't Repeat Yourself) principle to minimize redundancy when possible.
