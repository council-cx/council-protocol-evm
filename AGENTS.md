# The Council Protocol

Council is a startup and its context files are stored in different directories. The follow list states what you can find in the other directories. If you do not have access in the current workspace to the needed directories, please notify the user. Do not assume anything unless explicitly stated by the user.

- The system design with logos and guidelines
- The company information including problem, idea, technical proposal, team and other relevant details

## Project context:
- Solidity version: 0.8.13
- Dependencies: {DEPENDENCIES}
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
