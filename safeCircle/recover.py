import json
import sys

log_path = "/Users/tarshitgupta/.gemini/antigravity-ide/brain/691e86ed-dc6e-4300-a38b-1268c4f50c60/.system_generated/logs/transcript_full.jsonl"
target_file = "/Users/tarshitgupta/Projects/SafeCircle/safeCircle/lib/features/journey/presentation/screens/journey_history_screen.dart"

content = ""

try:
    with open(log_path, 'r') as f:
        for line in f:
            data = json.loads(line)
            # Check for tool_calls
            if 'tool_calls' in data:
                for call in data['tool_calls']:
                    args = call.get('args', {})
                    if args.get('TargetFile') == target_file:
                        if call['name'] == 'write_to_file':
                            content = args.get('CodeContent', '')
                        elif call['name'] == 'replace_file_content':
                            old_text = args.get('TargetContent', '')
                            new_text = args.get('ReplacementContent', '')
                            content = content.replace(old_text, new_text)
                        elif call['name'] == 'multi_replace_file_content':
                            chunks = args.get('ReplacementChunks', [])
                            for chunk in chunks:
                                old_text = chunk.get('TargetContent', '')
                                new_text = chunk.get('ReplacementContent', '')
                                content = content.replace(old_text, new_text)
    if content:
        with open(target_file, 'w') as f2:
            f2.write(content)
        print("Recovered file successfully!")
    else:
        print("No content found.")
except Exception as e:
    print(f"Error: {e}")
