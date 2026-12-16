import XCTest
#if targetEnvironment(simulator)
final class VoyageUI:XCTestCase {
    @MainActor func testSaveCycle(){
        continueAfterFailure=false
        let app=XCUIApplication(bundleIdentifier:"com.orneryd.AegirsOdessy")
        app.launchEnvironment["AEGIRS_ODESSY_UI_TEST"]=UUID().uuidString
        app.launch()
        func tap(_ label:String) {
            let item=app.buttons[label].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout:12),label)
            item.tap()
        }
        XCTAssertTrue(app.staticTexts["Your first dive starts at the surface."].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts["Ægir’s Odessy"].exists)
        tap("New voyage")
        tap("Shuffle")
        let world=app.textFields["World seed"]
        world.tap()
        world.typeText("42")
        let seed=world.value as? String
        XCTAssertTrue(seed?.hasSuffix("42")==true)
        tap("Start dive")
        XCTAssertTrue(app.buttons["Go"].waitForExistence(timeout:12))
        let center=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        center.press(forDuration:0.08,thenDragTo:center.withOffset(CGVector(dx:80,dy:110)))
        app.buttons["Go"].press(forDuration:1.45)
        sleep(1)
        func helm()->String {app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Pitch'")).firstMatch.label}
        let reading=helm()
        print("DIVE",reading)
        XCTAssertFalse(reading.hasPrefix("0 m"))
        XCTAssertTrue(reading.contains("Pitch -"))
        tap("Save and exit")
        XCTAssertTrue(app.buttons["Resume Voyage 1"].waitForExistence(timeout:10))
        app.terminate()
        app.launch()
        tap("Resume Voyage 1")
        XCTAssertTrue(app.buttons["Go"].waitForExistence(timeout:12))
        sleep(1)
        print("RESUMED",helm())
        XCTAssertEqual(helm().components(separatedBy:"Pitch").first,reading.components(separatedBy:"Pitch").first)
        tap("Save and exit")
        tap("Manage Voyage 1")
        tap("New from seed")
        XCTAssertTrue(world.waitForExistence(timeout:5))
        XCTAssertEqual(world.value as? String,seed)
        tap("Start dive")
        XCTAssertTrue(app.buttons["Go"].waitForExistence(timeout:12))
        sleep(1)
        XCTAssertTrue(helm().hasPrefix("0 m"))
        tap("Save and exit")
        tap("Manage Voyage 2")
        tap("Delete voyage")
        tap("Delete")
        XCTAssertTrue(app.buttons["Resume Voyage 1"].exists)
        XCTAssertFalse(app.buttons["Resume Voyage 2"].exists)
        tap("Manage Voyage 1")
        tap("Rename")
        let title=app.textFields["Name"]
        title.tap()
        title.typeText(" Reef")
        tap("Save name")
        XCTAssertTrue(app.buttons["Resume Voyage 1 Reef"].waitForExistence(timeout:5))
    }
}
#endif
