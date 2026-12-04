.PHONY: all clean run demo check size

all:
	bash scripts/build.sh

run: all
	open dist/Sable.app

demo:
	bash scripts/make_demo.sh

check: all demo
	bash scripts/check.sh

size: all
	@wc -c < dist/Sable.app/Contents/MacOS/Sable
	@du -sh dist/Sable.app
	@otool -L dist/Sable.app/Contents/MacOS/Sable

clean:
	rm -rf dist /tmp/sable.iconset
